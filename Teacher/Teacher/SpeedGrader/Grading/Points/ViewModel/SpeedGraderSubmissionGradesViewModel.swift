//
// This file is part of Canvas.
// Copyright (C) 2025-present  Instructure, Inc.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as
// published by the Free Software Foundation, either version 3 of the
// License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

import Combine
import CombineSchedulers
import Core
import CoreData
import Foundation

enum GradeInputType {
    case pointsTextField
    case percentageTextField
    case pointsDisplayOnly // for Complete/Incomplete
    case gradePicker // for GPA & Lettergrade
    case statusDisplayOnly // for Not Graded
}

enum GradeSavingState: Equatable, CaseIterable {
    case saving
    case saved
    case failure
    case idle
}

class SpeedGraderSubmissionGradesViewModel: ObservableObject {
    private struct GradeSavingParameters {
        let excused: Bool?
        let grade: String?
    }

    // MARK: - Outputs

    let state: ScreenState

    // Grading inputs
    @Published private(set) var gradeState: GradeState
    @Published private(set) var gradeInputType: GradeInputType?

    let gradeSavingState = CurrentValueSubject<GradeSavingState, Never>(.idle)

    /// A comment is for the pupil.
    var shouldShowComments: Bool { SchoolLogin.servesPupils }

    let shouldShowPointsInput: Bool
    let shouldShowSlider: Bool
    let shouldShowSelector: Bool
    @Published var sliderValue: Double = 0
    @Published var isNoGradeButtonDisabled: Bool = false
    /// Outside the field for the points.
    @Published private(set) var otherChoiceCount = 0
    let selectGradeOption = CurrentValueSubject<OptionItem?, Never>(nil)
    let didSelectGradeOption = PassthroughSubject<OptionItem?, Never>()

    // Grade summary
    @Published private(set) var shouldShowGradeSummary: Bool = false
    @Published private(set) var pointsRowModel: PointsRowViewModel?
    @Published private(set) var latePenaltyRowModel: LatePenaltyRowViewModel?
    @Published private(set) var finalGradeRowModel: FinalGradeRowViewModel?

    // Error alert
    @Published var isShowingErrorAlert: Bool = false
    @Published var isShowingGradeSavingErrorAlert: Bool = false
    private(set) var errorAlertViewModel: ErrorAlertViewModel = .init()

    // MARK: - Private Properties

    private let assignment: Assignment
    private let gradeInteractor: GradeInteractor
    private var cancellables = Set<AnyCancellable>()
    private let mainScheduler: AnySchedulerOf<DispatchQueue>
    private var autoHideCancellable: AnyCancellable?
    private var retryParams: GradeSavingParameters?
    /// Two saves at the same time could arrive in the wrong order, and the older one would win. So the next one waits for the answer.
    private var isSending = false
    private var waitingParams: GradeSavingParameters?
    /// After a swipe the page stays beside the next one, and nobody sees its mark for a failed save.
    private var isOnScreen = true
    /// From the start, because the hand-in can be gone later.
    private let notSavedLine: String
    private let sayOnOtherPage: (_ line: String, _ error: Error) -> Void
    private var lastError: Error?

    // MARK: - Init

    init(
        assignment: Assignment,
        submission: Submission,
        gradingScheme: GradingScheme? = nil,
        gradeInteractor: GradeInteractor,
        sayOnOtherPage: @escaping (_ line: String, _ error: Error) -> Void = { _, _ in },
        mainScheduler: AnySchedulerOf<DispatchQueue> = .main
    ) {
        self.notSavedLine = submission.gradeNotSavedLine(assignment: assignment)
        self.sayOnOtherPage = sayOnOtherPage
        self.assignment = assignment
        self.gradeInteractor = gradeInteractor
        self.mainScheduler = mainScheduler

        // On mobile we don't support Moderated Grading at the moment.
        // - It's multiple graders grading and then a moderator giving final grade.
        // - Course level feature, needs to be enabled before setting this on an assignment.
        // In that case we display a relevant empty panda.
        self.state = assignment.moderatedGrading ? .empty : .data

        self.gradeState = GradeStateInteractorLive.gradeState(usingOnly: assignment, gradingScheme: gradingScheme)

        self.shouldShowPointsInput = [.gpa_scale, .letter_grade].contains(assignment.gradingType)

        self.shouldShowSlider = !assignment.useRubricForGrading
            && [.points, .percent, .gpa_scale, .letter_grade].contains(assignment.gradingType)

        self.shouldShowSelector = [.pass_fail].contains(assignment.gradingType)

        updateGradeState(gradeState)

        updateGradeOnGradePickerSelection()
        observeGradeStateChanges()
    }

    // MARK: - Page

    func didShow() {
        isOnScreen = true
    }

    func didLeave() {
        guard isOnScreen else { return }
        isOnScreen = false
        // The message about a text that is no number can come while the page is closing.
        if gradeSavingState.value == .failure || isShowingErrorAlert {
            sayOnOtherPage(notSavedLine, lastError ?? NSError.internalError())
        }
    }

    /// A choice in another part of the page that also sets the result. All that is older must not go out after it: a number that is typed, one
    /// that waits, and one that a tap on the mark of a failed save would send again.
    func didChooseElsewhere() {
        otherChoiceCount += 1
        waitingParams = nil
        retryParams = nil
        lastError = nil
        if gradeSavingState.value == .failure { reportGradeSavingState(.idle) }
    }

    // MARK: - User Actions

    func removeGrade() {
        otherChoiceCount += 1
        saveGrade(grade: "")
    }

    func excuseStudent() {
        otherChoiceCount += 1
        saveGrade(excused: true)
    }

    func setGradeFromTextField(_ text: String, inputType: GradeInputTextFieldCell.InputType, locale: Locale = .current) {
        if let grade = Self.grade(ofText: text, inputType: inputType, locale: locale) {
            saveGrade(grade: grade)
        } else if isOnScreen {
            errorAlertViewModel = .invalidGrade(text)
            isShowingErrorAlert = true
        } else {
            sayOnOtherPage(notSavedLine, NSError.internalError())
        }
    }

    /// The teacher has typed the same text again after it was not saved, or has only been in the field. The server still does not have it.
    func sendTextAgainIfNotSaved(_ text: String, inputType: GradeInputTextFieldCell.InputType, locale: Locale = .current) {
        guard gradeSavingState.value == .failure, let retryParams, let grade = retryParams.grade,
              grade == Self.grade(ofText: text, inputType: inputType, locale: locale)
        else { return }
        saveGrade(retryParams)
    }

    func setPointsGrade(_ points: Double) {
        otherChoiceCount += 1
        saveGrade(grade: Self.grade(ofPoints: points))
    }

    func setPercentGrade(_ percent: Double) {
        otherChoiceCount += 1
        saveGrade(grade: Self.grade(ofPercent: percent))
    }

    func setGradeOption(_ item: OptionItem) {
        otherChoiceCount += 1
        saveGrade(grade: item.id)
    }

    func gradeSavingFailureTapped() {
        isShowingGradeSavingErrorAlert = true
    }

    func gradeSavingRetryTapped() {
        if let retryParams {
            saveGrade(retryParams)
        }
    }

    // MARK: - Private Methods

    /// As the server wants it. An empty text removes the result. Nil if the text is no number.
    private static func grade(ofText text: String, inputType: GradeInputTextFieldCell.InputType, locale: Locale) -> String? {
        if text.isEmpty { return "" }
        guard let value = text.number(writtenIn: locale) else { return nil }
        return switch inputType {
        case .points: grade(ofPoints: value)
        case .percentage: grade(ofPercent: value)
        }
    }

    private static func grade(ofPoints points: Double) -> String { String(points) }
    private static func grade(ofPercent percent: Double) -> String { "\(percent)%" }

    private func observeGradeStateChanges() {
        gradeInteractor.gradeState
            .removeDuplicates()
            .sink { [weak self] in
                self?.updateGradeState($0)
            }
            .store(in: &cancellables)
    }

    private func updateGradeOnGradePickerSelection() {
        didSelectGradeOption
            // Not removing duplicates, because it would swallow reselecting the last selected option
            // if it was deselected in the meantime from elsewhere.
            .sink { [weak self] in
                if let gradeOption = $0 {
                    self?.setGradeOption(gradeOption)
                } else {
                    self?.removeGrade()
                }
            }
            .store(in: &cancellables)
    }

    private func updateGradeState(_ gradeState: GradeState) {
        self.gradeState = gradeState

        gradeInputType = gradeState.gradeInputType
        sliderValue = gradeState.score
        isNoGradeButtonDisabled = (!gradeState.isGraded && !gradeState.isExcused)

        if gradeState.gradeOptions.isNotEmpty {
            let selectedOption = gradeState.gradeOptions.option(with: gradeState.originalGrade)
            selectGradeOption.send(selectedOption)
        }

        shouldShowGradeSummary = (!gradeState.isExcused && gradeState.gradingType != .not_graded)
        pointsRowModel = gradeState.pointsRowModel
        latePenaltyRowModel = gradeState.latePenaltyRowModel
        finalGradeRowModel = gradeState.finalGradeRowModel
    }

    private func saveGrade(excused: Bool? = nil, grade: String? = nil) {
        saveGrade(GradeSavingParameters(excused: excused, grade: grade))
    }

    private func saveGrade(_ params: GradeSavingParameters) {
        retryParams = params
        reportGradeSavingState(.saving)
        if isSending {
            waitingParams = params
        } else {
            send(params)
        }
    }

    private func send(_ params: GradeSavingParameters) {
        isSending = true
        // It keeps this model until the answer comes. The page can be closed by then, but the next save must go out and the teacher must hear
        // of an error all the same.
        var subscription: AnyCancellable?
        subscription = gradeInteractor.saveGrade(excused: params.excused, grade: params.grade)
            .receive(on: mainScheduler)
            .sink(
                receiveCompletion: { [self] completion in
                    subscription?.cancel()
                    subscription = nil
                    didSend(completion)
                },
                receiveValue: { _ in }
            )
    }

    private func didSend(_ completion: Subscribers.Completion<Error>) {
        isSending = false
        if let next = waitingParams {
            waitingParams = nil
            send(next)
        } else if case .failure(let error) = completion {
            // The teacher has made a newer choice elsewhere meanwhile.
            guard retryParams != nil else { return reportGradeSavingState(.idle) }
            lastError = error
            reportGradeSavingState(.failure)
            if !isOnScreen { sayOnOtherPage(notSavedLine, error) }
        } else {
            reportGradeSavingState(.saved)
        }
    }

    private func reportGradeSavingState(_ state: GradeSavingState) {
        autoHideCancellable = nil
        gradeSavingState.send(state)

        if state == .saved {
            autoHideCancellable = Just(GradeSavingState.idle)
                .delay(for: 3, scheduler: mainScheduler)
                .sink { [weak self] in self?.gradeSavingState.send($0) }
        }
    }
}

// MARK: - GradeState Extension

extension GradeState {

    var pointsRowModel: PointsRowViewModel? {
        if gradingType == .points, !hasLateDeduction {
            return nil
        }
        return PointsRowViewModel(
            currentPoints: originalScoreWithoutMetric,
            maxPointsWithUnit: pointsPossibleText,
            a11yMaxPointsWithUnit: String(localized: "out of \(pointsPossibleAccessibilityText)", bundle: .teacher, comment: "Example: 'out of 10 points'")
        )
    }

    var latePenaltyRowModel: LatePenaltyRowViewModel? {
        guard hasLateDeduction else { return nil }

        return LatePenaltyRowViewModel(
            penaltyText: pointsDeductedText,
            a11yPenaltyText: pointsDeductedAccessibilityText
        )
    }

    var finalGradeRowModel: FinalGradeRowViewModel {
        let suffix: FinalGradeRowViewModel.SuffixType
        switch gradingType {
        case .percent:
            suffix = .percentage
        case .pass_fail, .letter_grade, .gpa_scale, .not_graded:
            suffix = .none
        case .points:
            suffix = .maxGradeWithUnit(pointsPossibleText, pointsPossibleAccessibilityText)
        }

        let a11yGradeText: String?
        switch gradingType {
        case .points, .percent, .pass_fail, .not_graded:
            a11yGradeText = finalGradeWithoutMetric
        case .letter_grade, .gpa_scale:
            a11yGradeText = String.format(accessibilityLetterGrade: finalGradeWithoutMetric)
        }

        return FinalGradeRowViewModel(
            gradeText: finalGradeWithoutMetric,
            a11yGradeText: a11yGradeText,
            suffixType: suffix,
            isGradedButNotPosted: isGradedButNotPosted
        )
    }
}

private extension GradeState {
    var gradeInputType: GradeInputType {
        switch gradingType {
        case .percent:
            .percentageTextField
        case .points:
            .pointsTextField
        case .pass_fail:
            .pointsDisplayOnly
        case .gpa_scale, .letter_grade:
            .gradePicker
        case .not_graded:
            .statusDisplayOnly
        }
    }
}
