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
    // MARK: - Outputs

    let state: ScreenState

    // Grading inputs
    @Published private(set) var gradeState: GradeState
    @Published private(set) var gradeInputType: GradeInputType?

    let gradeSavingState = CurrentValueSubject<GradeSavingState, Never>(.idle)

    /// Names the result that the server does not have, and the one that is there now: it can be newer, and "Retry" would take its place. It
    /// stands in the drawer, because that can cover the mark beside the student.
    @Published private(set) var gradeNotSavedMessage: String?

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
    private let sender: GradeSender
    /// Sent from an earlier page of this student and not saved yet.
    @Published private var unsavedGrade: GradeSender.Grade?
    /// The server has it, but the new value is not on the page yet. Without this one, the field would show the old number for a moment.
    private var isUnsavedGradeOnServer = false
    /// After a swipe the page stays beside the next one, and nobody sees its mark for a failed save.
    private(set) var isOnScreen = true
    /// From the start, because the hand-in can be gone later.
    private let notSavedLine: String
    private let sayOnOtherPage: (_ line: String, _ error: Error) -> Void

    // MARK: - Init

    init(
        assignment: Assignment,
        submission: Submission,
        gradingScheme: GradingScheme? = nil,
        gradeInteractor: GradeInteractor,
        sender: GradeSender? = nil,
        sayOnOtherPage: @escaping (_ line: String, _ error: Error) -> Void = { _, _ in },
        mainScheduler: AnySchedulerOf<DispatchQueue> = .main
    ) {
        let notSavedLine = submission.gradeNotSavedLine(assignment: assignment)
        self.notSavedLine = notSavedLine
        self.sayOnOtherPage = sayOnOtherPage
        self.sender = sender ?? GradeSender(
            save: { gradeInteractor.saveGrade(excused: $0.excused, grade: $0.grade) },
            sayOnOtherPage: { sayOnOtherPage(notSavedLine, $0) },
            scheduler: mainScheduler
        )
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
        observeSender()
        self.sender.didShow(self)
    }

    // MARK: - Page

    func didShow() {
        isOnScreen = true
        sender.didShow(self)
    }

    /// - parameter hasUnreadError: The message about a text that is no number can come while the page is closing.
    func didLeave(hasUnreadError: Bool) {
        guard isOnScreen else { return }
        isOnScreen = false
        if hasUnreadError, gradeSavingState.value != .failure { sayNotSaved() }
        sender.didLeave(self)
    }

    func sayNotSaved() {
        sayOnOtherPage(notSavedLine, NSError.internalError())
    }

    /// A choice in another part of the page that also sets the result. All that is older must not go out after it: a number that is typed, one
    /// that waits, and one that a tap on the mark of a failed save would send again.
    /// - parameter isStep: It is a step or points of the matrix. If the server refuses that, the older result is offered again.
    func didChooseElsewhere(isStep: Bool = false) {
        otherChoiceCount += 1
        unsavedGrade = nil
        sender.forgetGrade(isStep: isStep)
    }

    /// A result that is on its way still arrives before the status. But one that was refused is older, and "Retry" would send it after the
    /// status.
    func didChooseStatus() {
        if gradeSavingState.value == .failure { didChooseElsewhere() }
    }

    /// The text of a result that an earlier page of this student has sent and that the server does not have yet. Nil if there is none.
    func unsavedText(inputType: GradeInputTextFieldCell.InputType, locale: Locale = .current) -> String? {
        guard let grade = unsavedGrade?.grade else { return nil }
        if grade.isEmpty { return "" }
        guard grade.hasSuffix("%") == (inputType == .percentage) else { return nil }
        let number = Double(grade.replacingOccurrences(of: "%", with: ""))
        return number?.formatted(.number.grouping(.never).precision(.fractionLength(0...6)).locale(locale))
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
            sayNotSaved()
        }
    }

    /// The teacher has typed the same text again after it was not saved, or has only been in the field. The server still does not have it.
    func sendTextAgainIfNotSaved(_ text: String, inputType: GradeInputTextFieldCell.InputType, locale: Locale = .current) {
        guard let grade = sender.unsavedGrade?.grade, grade == Self.grade(ofText: text, inputType: inputType, locale: locale) else { return }
        sender.sendAgain()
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

    /// It names the result that "Retry" sends. That can be an older one than the field shows.
    var gradeSavingErrorMessage: String {
        guard let name = sender.unsavedGrade.map({ textOfResult($0) }) else {
            return String(localized: "There was an error while saving your grade modification. You can retry, or try again later.", bundle: .teacher)
        }
        return String(localized: "“\(name)” could not be saved. Try again.", bundle: .teacher)
    }

    private func textOfResult(_ unsaved: GradeSender.Grade) -> String {
        if unsaved.excused == true { return String(localized: "Excused", bundle: .teacher) }
        guard let grade = unsaved.grade, grade.isNotEmpty else { return String(localized: "No Grade", bundle: .teacher) }
        if let option = gradeState.gradeOptions.first(where: { $0.id == grade }) { return option.title }
        if let points = Double(grade) { return String.format(pts: points) }
        if grade.hasSuffix("%"), let percent = Double(grade.dropLast()) { return GradeFormatter.percent(percent) }
        return grade
    }

    private func updateNotSavedMessage(_ state: GradeSavingState) {
        let message = state == .failure ? sender.unsavedGrade.map { notSavedMessage($0) } : nil
        if message != gradeNotSavedMessage { gradeNotSavedMessage = message }
    }

    private func notSavedMessage(_ unsaved: GradeSender.Grade) -> String {
        let name = textOfResult(unsaved)
        let line = String(localized: "“\(name)” could not be saved.", bundle: .teacher)
        // The same one can be old: the phone has not heard then that a note in the matrix has changed it.
        guard let current = textOfCurrentResult, current != name else { return line }
        return line + " " + String(localized: "Now: \(current).", bundle: .teacher)
    }

    private var textOfCurrentResult: String? {
        if gradeState.isExcused { return textOfResult(.init(excused: true, grade: nil)) }
        return gradeState.originalGrade?.nilIfEmpty.map { textOfResult(.init(excused: nil, grade: $0)) }
    }

    func gradeSavingRetryTapped() {
        sender.sendAgain()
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
        if isUnsavedGradeOnServer { unsavedGrade = nil }

        updateNotSavedMessage(gradeSavingState.value)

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
        save(.init(excused: excused, grade: grade))
    }

    private func save(_ grade: GradeSender.Grade) {
        // The text from the earlier page would still stand in the field if this save fails.
        if unsavedGrade != nil { unsavedGrade = grade }
        sender.send(grade)
    }

    private func observeSender() {
        // A page that opens again while something is on its way shows that, and not the old value of the server.
        if sender.hasUnsentWork { unsavedGrade = sender.unsavedGrade }
        sender.state
            .sink { [weak self] state in
                guard let self else { return }
                isUnsavedGradeOnServer = state == .saved
                if state == .idle { unsavedGrade = nil }
                reportGradeSavingState(state)
            }
            .store(in: &cancellables)
    }

    private func reportGradeSavingState(_ state: GradeSavingState) {
        autoHideCancellable = nil
        // First, because a screen reader reads it when it hears of the new state.
        updateNotSavedMessage(state)
        gradeSavingState.send(state)

        if state == .saved {
            autoHideCancellable = Just(GradeSavingState.idle)
                .delay(for: 3, scheduler: mainScheduler)
                .sink { [weak self] in
                    // The new value can be the same as the old one, and then nobody says that it has come.
                    self?.unsavedGrade = nil
                    self?.gradeSavingState.send($0)
                }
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
