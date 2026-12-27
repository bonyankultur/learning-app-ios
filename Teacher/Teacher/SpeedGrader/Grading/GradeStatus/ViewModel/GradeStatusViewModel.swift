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

import Core
import Combine
import CombineSchedulers
import SwiftUI

class GradeStatusViewModel: ObservableObject {
    // MARK: - Outputs
    @Published private(set) var selectedOption: OptionItem {
        didSet {
            shouldHideSelectedOptionTitle = (selectedOption.id == GradeStatus.none.id)
        }
    }
    @Published private(set) var shouldHideSelectedOptionTitle: Bool
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var isShowingDaysLateSection: Bool = false
    @Published private(set) var daysLate: String = ""
    @Published private(set) var daysLateA11yLabel: String = ""
    @Published private(set) var dueDate: String = ""
    @Published var isShowingSaveFailedAlert: Bool = false

    let daysLateA11yHint = String(localized: "Double-tap to change late days number.", bundle: .teacher)
    let options: [OptionItem]
    let errorAlertViewModel = ErrorAlertViewModel(
        title: String(localized: "Error", bundle: .teacher),
        message: String(localized: "Failed to save grade status.\nPlease try again.", bundle: .teacher),
        buttonTitle: String(localized: "OK", bundle: .teacher)
    )

    /// Only a choice that goes out. The same status again does nothing.
    let willSendGradeStatus = PassthroughSubject<GradeStatus, Never>()

    // MARK: - Inputs
    let didSelectGradeStatus = PassthroughSubject<OptionItem, Never>()
    let didChangeAttempt = PassthroughSubject<Int, Never>()
    let didChangeLateDaysValue = PassthroughSubject<String, Never>()

    // MARK: - Private
    private let interactor: GradeStatusInteractor
    private let submissionId: String
    private let userId: String
    private let scheduler: AnySchedulerOf<DispatchQueue>
    /// A status can take away the result. So it waits for a result that is on its way, or that one would arrive last.
    private let sender: GradeSender?
    private var subscriptions = Set<AnyCancellable>()
    private var databaseObservation: AnyCancellable?
    private var failedStatus: GradeStatus?
    /// The one of the server, as far as the phone knows. A result can have changed it while another choice was on its way.
    private var storedOption: OptionItem?
    /// The message about it can come while the page is closing.
    var isSayingThatExcusedFailed: Bool { isShowingSaveFailedAlert && failedStatus == .excused }

    init(
        userId: String,
        submissionId: String,
        attempt: Int,
        interactor: GradeStatusInteractor,
        sender: GradeSender? = nil,
        scheduler: AnySchedulerOf<DispatchQueue> = .main
    ) {
        self.userId = userId
        self.submissionId = submissionId
        self.interactor = interactor
        self.scheduler = scheduler
        self.sender = sender
        // Placeholder until we read the actual status from the database.
        self.selectedOption = .from(.none)
        self.shouldHideSelectedOptionTitle = true

        // If we receive no statuses from the API we fall back to the none status
        options = (interactor.gradeStatuses.nilIfEmpty ?? [.none])
            .map { OptionItem.from($0) }

        uploadGradeStatus(on: didSelectGradeStatus)
        observeGradeStatusOnAttemptInDatabase(on: didChangeAttempt)
        uploadLateDays(on: didChangeLateDaysValue)
        didChangeAttempt.send(attempt)
    }

    private func uploadGradeStatus(
        on publisher: PassthroughSubject<OptionItem, Never>
    ) {
        publisher
            .compactMap { [weak self, submissionId, userId, interactor, sender] selectedOption -> (OptionItem, GradeStatus, AnyPublisher<Void, Error>)? in
                guard
                    let self,
                    let selectedStatus = interactor.gradeStatuses.element(for: selectedOption)
                else {
                    return nil
                }
                // If the user selects the same option, we don't need to do anything. But a result that the server does not have yet would take
                // away "Excused" when it arrives, so the same choice is a new one then.
                let isNewerThanResult = selectedStatus == .excused && sender?.hasResultAfterExcused == true
                guard self.selectedOption != selectedOption || isNewerThanResult else { return nil }

                self.willSendGradeStatus.send(selectedStatus)
                self.isLoading = true
                let oldOption = self.selectedOption
                // We select the option now to make voiceover properly handle focus
                // after the menu is dismissed. If the request fails we revert to the old value.
                self.selectedOption = selectedOption

                // If late is not selected we instantly hide the days late section to avoid
                // inconsistencies of it being edited while the status change request is in progress.
                if interactor.gradeStatuses.element(for: selectedOption) != .late {
                    self.isShowingDaysLateSection = false
                }

                let customGradeStatusId = selectedStatus.isUserDefined ? selectedStatus.id : nil
                let latePolicyStatus = selectedStatus.isUserDefined ? nil : selectedStatus.id
                let update = {
                    interactor.updateSubmissionGradeStatus(
                        submissionId: submissionId,
                        userId: userId,
                        customGradeStatusId: customGradeStatusId,
                        latePolicyStatus: latePolicyStatus
                    )
                }
                // It takes its place in the line now, and not after the announcement. A result that is typed after it is newer.
                let answer: AnyPublisher<Void, Error> = if let sender {
                    sender.run(saysError: selectedStatus == .excused, update)
                } else {
                    Deferred(createPublisher: update).eraseToAnyPublisher()
                }
                return (oldOption, selectedStatus, answer)
            }
            .flatMap { (oldOption: OptionItem, selectedStatus: GradeStatus, answer: AnyPublisher<Void, Error>) in
                UIAccessibility.announcePersistently(
                    String(localized: "Saving grade status.", bundle: .teacher)
                )
                .map { (oldOption, selectedStatus, answer) }
            }
            .flatMap { (oldOption: OptionItem, selectedStatus: GradeStatus, answer: AnyPublisher<Void, Error>) in
                answer
                    .mapToResult()
                    .map { ($0, oldOption, selectedStatus) }
            }
            .flatMap { (result: Result<Void, Error>, oldOption: OptionItem, selectedStatus: GradeStatus) in
                Self.announceSuccessfulSaveIfNecessary(result: result, oldOption: oldOption)
                    .map { ($0.0, $0.1, selectedStatus) }
            }
            .receive(on: scheduler)
            .sink { [weak self] (result: Result<Void, Error>, oldOption: OptionItem, selectedStatus: GradeStatus) in
                guard let self else { return }

                if result.isFailure {
                    failedStatus = selectedStatus
                    selectedOption = storedOption ?? oldOption
                    isShowingSaveFailedAlert = true
                }

                isLoading = false

                if interactor.gradeStatuses.element(for: selectedOption) == .late {
                    isShowingDaysLateSection = true
                }
            }
            .store(in: &subscriptions)
    }

    private func observeGradeStatusOnAttemptInDatabase(on publisher: PassthroughSubject<Int, Never>) {
        publisher
            .receive(on: scheduler)
            .sink { [weak self] attempt in
                guard let self else { return }
                let gradeStatusChanged = self.interactor.observeGradeStatusChanges(
                    submissionId: self.submissionId,
                    attempt: attempt
                )
                self.refreshGradeStatus(on: gradeStatusChanged)
            }
            .store(in: &subscriptions)
    }

    private func refreshGradeStatus(on publisher: AnyPublisher<(GradeStatus, daysLate: Double, dueDate: Date?), Never>) {
        databaseObservation = publisher
            .map { (status, daysLate, dueDate) -> (OptionItem, daysLate: Double, dueDate: String) in
                (OptionItem.from(status), daysLate, dueDate?.relativeDateTimeString ?? "")
            }
            .receive(on: scheduler)
            .sink { [weak self] (option, daysLateValue, dueDate) in
                guard let self else { return }
                storedOption = option
                selectedOption = option
                isShowingDaysLateSection = (interactor.gradeStatuses.element(for: option) == .late)
                self.daysLate = Self.daysLateFormatter.string(from: NSNumber(value: daysLateValue)) ?? ""
                self.dueDate = dueDate.isEmpty ? String(localized: "No Due Date", bundle: .teacher)
                                               : String(localized: "Due \(dueDate)", bundle: .teacher)
                daysLateA11yLabel = {
                    let daysLateLabelText = String(localized: "Days late", bundle: .teacher)
                    let daysLateValueText = self.daysLate
                    let dueDateText = dueDate.isEmpty
                        ? String(localized: "No due date was set", bundle: .teacher)
                        : String(localized: "Due date was on \(dueDate)", bundle: .teacher)
                    return [
                        daysLateLabelText,
                        daysLateValueText,
                        dueDateText
                    ].accessibilityJoined()
                }()
            }
    }

    private func uploadLateDays(on publisher: PassthroughSubject<String, Never>) {
        let submissionId = self.submissionId
        let userId = self.userId

        publisher
            .compactMap { textInput -> Double? in
                textInput.doubleValueByFixingDecimalSeparator
            }
            .map { [weak self, interactor, sender] newLateDays -> AnyPublisher<Void, Error> in
                self?.isLoading = true
                let update = { interactor.updateLateDays(submissionId: submissionId, userId: userId, daysLate: newLateDays) }
                // In the line of the results, because the server makes a new result of both.
                return if let sender {
                    sender.run(saysError: false, isChoice: false, update)
                } else {
                    Deferred(createPublisher: update).eraseToAnyPublisher()
                }
            }
            .flatMap { answer in
                UIAccessibility.announcePersistently(
                    String(localized: "Saving days late.", bundle: .teacher)
                )
                .map { answer }
            }
            .flatMap { answer in
                answer.mapToResult()
            }
            .flatMap { result in
                if result.isSuccess {
                    return UIAccessibility.announcePersistently(
                        String(localized: "Days late successfully saved.", bundle: .teacher)
                    )
                    .map { result }
                    .eraseToAnyPublisher()
                } else {
                    return Just(result).eraseToAnyPublisher()
                }
            }
            .receive(on: scheduler)
            .sink { [weak self] result in
                if result.isFailure {
                    self?.failedStatus = nil
                    self?.isShowingSaveFailedAlert = true
                }

                self?.isLoading = false
            }
            .store(in: &subscriptions)
    }

    private static func announceSuccessfulSaveIfNecessary(
        result: Result<Void, Error>,
        oldOption: OptionItem
    ) -> AnyPublisher<(Result<Void, Error>, OptionItem), Never> {
        if result.isFailure {
            return Just((result, oldOption))
                .eraseToAnyPublisher()
        }

        return UIAccessibility.announcePersistently(
            String(localized: "Grade status successfully saved.", bundle: .teacher)
        )
        .map { (result, oldOption) }
        .eraseToAnyPublisher()
    }
}

extension GradeStatusViewModel {
    private static let daysLateFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale.current
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false // see `String.number(writtenIn:)`
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 3 // 1 hour is 0,04166667 days
        return formatter
    }()
}

private extension OptionItem {

    static func from(_ status: GradeStatus) -> OptionItem {
        OptionItem(id: status.id, title: status.name)
    }
}
