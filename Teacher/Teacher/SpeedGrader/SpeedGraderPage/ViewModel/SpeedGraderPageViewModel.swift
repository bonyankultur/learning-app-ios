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
import Core
import CoreData
import SwiftUI

class SpeedGraderPageViewModel: ObservableObject {

    // MARK: - Outputs

    @Published private(set) var attemptPickerOptions: [OptionItem] = []
    @Published private(set) var attempts: [Submission] = []
    @Published private(set) var selectedAttempt: Submission
    @Published private(set) var selectedAttemptNumber: Int = 0
    @Published private(set) var selectedAttemptTitle: String = ""
    @Published private(set) var hasSubmissions: Bool = false

    @Published private(set) var hasMultipleFiles: Bool = false
    @Published private(set) var filePickerOptions: [OptionItem] = []
    @Published private(set) var selectedFile: File?
    @Published private(set) var selectedFileNumber: Int = 0
    @Published private(set) var selectedFileName: String = ""

    /// Set if the chosen attempt or file is a recording. The page then has a player at its top, and no drawer.
    @Published private(set) var recording: RecordingPlayerViewModel.Recording?

    @Published private(set) var isDetailsTabEmpty: Bool = true

    @Published private(set) var contextColor = Color(Brand.shared.primary)

    let assignment: Assignment
    /// The newest attempt at the time when the page opened.
    @Published private(set) var submission: Submission

    // sub-viewmodels
    let commentListViewModel: SubmissionCommentListViewModel
    let gradeStatusViewModel: GradeStatusViewModel
    let submissionWordCountViewModel: SubmissionWordCountViewModel
    let studentNotesViewModel: StudentNotesViewModel
    let rubricsViewModel: RubricsViewModel
    let gradeViewModel: SpeedGraderSubmissionGradesViewModel
    let fileSharer: StudentFileSharer
    let recordingPlayer: RecordingPlayerViewModel

    var gradeSavingStatePublisher: CurrentValueSubject<GradeSavingState, Never> {
        gradeViewModel.gradeSavingState
    }

    var gradeSavingFailureTapped: () -> Void {
        gradeViewModel.gradeSavingFailureTapped
    }

    // MARK: - Inputs

    /// The page sets it. The hand-in that goes away can have the focus, see `FileViewer`, so it must give it up before anything changes.
    var giveUpFocus: () -> Void = {}
    /// Until the first swipe nobody says who is shown. Then it is this one.
    private var isShown = true
    private var leaving: DispatchWorkItem?

    // MARK: - Private properties

    private var subscriptions = Set<AnyCancellable>()
    /// The page keeps the numbers. Another page over it can load the hand-ins again, and then the objects here can be gone.
    private let userID: String
    private var submissionAttemptNumber: Int
    private var selectedFileID: String?

    init(
        assignment: Assignment,
        latestSubmission: Submission,
        contextColor: AnyPublisher<Color, Never>,
        gradeViewModel: SpeedGraderSubmissionGradesViewModel,
        gradeStatusViewModel: GradeStatusViewModel,
        commentListViewModel: SubmissionCommentListViewModel,
        rubricsViewModel: RubricsViewModel,
        submissionWordCountViewModel: SubmissionWordCountViewModel,
        studentNotesViewModel: StudentNotesViewModel,
        fileSharer: StudentFileSharer,
        recordingPlayer: RecordingPlayerViewModel = .init(),
        shownUserID: AnyPublisher<String, Never>
    ) {
        self.assignment = assignment
        self.submission = latestSubmission
        self.selectedAttempt = latestSubmission
        self.userID = latestSubmission.userID
        self.submissionAttemptNumber = latestSubmission.attempt

        self.gradeViewModel = gradeViewModel
        self.gradeStatusViewModel = gradeStatusViewModel
        self.commentListViewModel = commentListViewModel
        self.rubricsViewModel = rubricsViewModel
        self.submissionWordCountViewModel = submissionWordCountViewModel
        self.studentNotesViewModel = studentNotesViewModel
        self.fileSharer = fileSharer
        self.recordingPlayer = recordingPlayer

        contextColor.assign(to: &$contextColor)

        observeDetailsTabComponentsEmptyState()
        observeAttemptChangesInDatabase()
        observeShownPage(shownUserID)
        observeOtherChoices()
        open(attemptNumber: submission.attempt)
    }

    private func observeDetailsTabComponentsEmptyState() {
        Publishers.CombineLatest3(
            submissionWordCountViewModel.$hasContent,
            studentNotesViewModel.$hasContent,
            fileSharer.$title
        )
        .sink { [weak self] in
            self?.isDetailsTabEmpty = !($0.0 || $0.1 || $0.2 != nil)
        }
        .store(in: &subscriptions)
    }

    /// After a swipe to another student, this page stays beside the new one and does not hear that it is gone.
    private func observeShownPage(_ shownUserID: AnyPublisher<String, Never>) {
        shownUserID
            .filter { [userID] in $0 != userID }
            .sink { [weak self] _ in
                self?.isShown = false
                self?.stop()
            }
            .store(in: &subscriptions)
        // The first student has no swipe. The list was loaded a moment ago then.
        shownUserID
            .filter { [userID] in $0 == userID }
            .sink { [weak self] _ in
                self?.isShown = true
                self?.gradeViewModel.didShow()
                self?.rubricsViewModel.didShow()
            }
            .store(in: &subscriptions)
    }

    /// "Excused" stands also in the menu of the status, and the matrix can set the result.
    private func observeOtherChoices() {
        gradeStatusViewModel.willSendGradeStatus
            .sink { [weak self] status in
                if status == .excused {
                    self?.gradeViewModel.didChooseElsewhere()
                } else {
                    self?.gradeViewModel.didChooseStatus()
                }
            }
            .store(in: &subscriptions)

        guard assignment.useRubricForGrading else { return }
        for criterion in rubricsViewModel.criterionViewModels {
            Publishers.Merge(criterion.$stepTapCount.dropFirst(), criterion.$typedPointsCount.dropFirst())
                .sink { [weak self] _ in self?.gradeViewModel.didChooseElsewhere(isStep: true) }
                .store(in: &subscriptions)
        }
    }

    /// The teacher leaves the page.
    func stop() {
        stopFiles()
        leave()
    }

    /// When an iPad turns, the page goes away and comes back at once. Then nothing must be said as if the teacher had left it.
    func didDisappear() {
        stopFiles()
        rubricsViewModel.pageDidChange(isAway: true)
        leaving?.cancel()
        // As they are now: a message can close together with its page, and nobody has read it.
        let messages = openMessages
        // Strong: the page can be gone by then, and an error must still be said.
        let work = DispatchWorkItem { [self] in leave(messages) }
        leaving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func stopFiles() {
        fileSharer.cancel()
        recordingPlayer.stop()
    }

    private var openMessages: (grade: Bool, excused: Bool, matrix: Bool) {
        (gradeViewModel.isShowingErrorAlert, gradeStatusViewModel.isSayingThatExcusedFailed, rubricsViewModel.isShowingErrorAlert)
    }

    private func leave(_ unread: (grade: Bool, excused: Bool, matrix: Bool) = (false, false, false)) {
        leaving?.cancel()
        leaving = nil
        let open = openMessages
        if gradeViewModel.isOnScreen, open.excused || unread.excused { gradeViewModel.sayNotSaved() }
        gradeViewModel.didLeave(hasUnreadError: open.grade || unread.grade)
        rubricsViewModel.didLeave(hasUnreadError: open.matrix || unread.matrix)
    }

    /// The page beside the one on the screen appears too, and nobody sees it.
    func didAppear() {
        leaving?.cancel()
        leaving = nil
        rubricsViewModel.pageDidChange(isAway: false)
        guard isShown else { return }
        gradeViewModel.didShow()
        rubricsViewModel.didAppear()
    }

    /// As in the line above the page: a group has its own name, and with hidden names it is only "Student".
    var studentName: String { UserNameModel(submission: submission, assignment: assignment).name }

    /// With the number of the newest attempt, if there is a choice.
    var selectedAttemptOfAll: String? {
        guard attempts.count > 1, let newest = attempts.map(\.attempt).max() else { return nil }
        return String(localized: "Attempt \(selectedAttemptNumber) of \(newest)", bundle: .teacher)
    }

    func didSelectAttempt(attemptNumber: Int) {
        giveUpFocus()
        open(attemptNumber: attemptNumber)
    }

    private func open(attemptNumber: Int) {
        NotificationCenter.default.post(
            name: .SpeedGraderAttemptPickerChanged,
            object: SpeedGraderAttemptChangeInfo(attemptIndex: attemptNumber, userId: userID)
        )
        selectedAttempt = attempts.first { $0.attempt == attemptNumber } ?? submission
        selectedAttemptNumber = attemptNumber
        selectedAttemptTitle = String.format(attemptNumber: attemptNumber)

        showFiles(selected: nil)

        gradeStatusViewModel.didChangeAttempt.send(attemptNumber)
        submissionWordCountViewModel.didChangeAttempt.send(attemptNumber)
    }

    /// - parameters:
    ///   - selected: The number of the file that is open and stays open. Without one, the first file opens.
    private func showFiles(selected: String?) {
        let hasFiles = selectedAttempt.type == .online_upload && selectedAttempt.attachments?.isNotEmpty ?? false
        hasMultipleFiles = hasFiles && selectedAttempt.attachments?.count ?? 0 > 1
        if hasFiles {
            let files = selectedAttempt.attachmentsSorted
            filePickerOptions = files.compactMap { file in
                guard let fileId = file.id else { return nil }
                return OptionItem(
                    id: fileId,
                    title: file.shownName
                )
            }
            didSelectFile(files.first { $0.id == selected } ?? files.first)
        } else {
            filePickerOptions = []
            didSelectFile(nil)
        }
    }

    func didSelectFile(fileId: String?) {
        giveUpFocus()
        let file = selectedAttempt.attachments?.first { $0.id == fileId }
        didSelectFile(file)
    }

    private func didSelectFile(_ file: File?) {
        self.selectedFile = file
        selectedFileID = file?.id
        selectedFileName = file?.shownName ?? ""
        recording = makeRecording(file)
        if recording == nil { recordingPlayer.stop() }
        fileSharer.show(
            selectedAttempt,
            file: file,
            studentName: submission.studentFile(.file, assignment: assignment).studentName
        )

        if let fileIndex = filePickerOptions.firstIndex(where: { $0.id == file?.id }) {
            selectedFileNumber = fileIndex + 1
        } else {
            selectedFileNumber = 0
        }
    }

    private func makeRecording(_ file: File?) -> RecordingPlayerViewModel.Recording? {
        switch selectedAttempt.type {
        case .online_upload:
            guard let file, file.isAudio, let id = file.id, let url = file.url else { return nil }
            return .init(id: id, url: url)
        case .media_recording:
            guard let media = selectedAttempt.mediaComment, media.mediaType == .audio, let url = media.url else { return nil }
            return .init(id: media.mediaID, url: url)
        default:
            return nil
        }
    }

    private func observeAttemptChangesInDatabase() {
        let useCase = LocalUseCase<Submission>(scope: Scope(
            predicate: NSPredicate(key: #keyPath(Submission.assignmentID), equals: assignment.id)
                .and(NSPredicate(key: #keyPath(Submission.userID), equals: userID)),
            order: [NSSortDescriptor(key: #keyPath(Submission.attempt), ascending: false)]
        ))
        ReactiveStore(useCase: useCase)
            .getEntities(keepObservingDatabaseChanges: true)
            .replaceError(with: [])
            .receive(on: DispatchQueue.main)
            .sink { [weak self] (saved: [Submission]) in
                guard let self else { return }
                // Without a hand-in there is one all the same, for the points. It is no attempt.
                attempts = saved.filter { $0.submittedAt != nil }
                takeObjects(from: saved)
                let latestAttemptIndex = attempts.first?.attempt ?? 0
                hasSubmissions = latestAttemptIndex > 0
                updateAttemptPickerOptions()
            }
            .store(in: &subscriptions)
    }

    /// The attempt and the file that are open stay open.
    private func takeObjects(from saved: [Submission]) {
        // The student can also be gone from the task. What the page shows stays then.
        guard let newest = saved.first(where: \.isLatest) ?? saved.first else { return }

        let latest = saved.first { $0.attempt == submissionAttemptNumber } ?? newest
        if latest !== submission {
            latest.fetchedGroup = latest.fetchedGroup ?? submission.fetchedGroup
            submission = latest
        }
        submissionAttemptNumber = latest.attempt

        guard let selected = saved.first(where: { $0.attempt == selectedAttemptNumber }) else {
            // The first hand-in has come while the page was open. Before it there was nothing that can have the focus, and the teacher can be
            // writing a comment. So only an attempt that is gone gives it up.
            if selectedAttemptNumber > 0 { giveUpFocus() }
            return open(attemptNumber: newest.attempt)
        }
        guard selected !== selectedAttempt else { return }
        selected.fetchedGroup = selected.fetchedGroup ?? selectedAttempt.fetchedGroup
        selectedAttempt = selected
        showFiles(selected: selectedFileID)
    }

    private func updateAttemptPickerOptions() {
        attemptPickerOptions = attempts.map { attempt in
            let title = String.format(attemptNumber: attempt.attempt)
            let subtitle = attempt.submittedAt?.dateTimeString
            let accessibilityLabel = subtitle.map {
                let format = String(localized: "%1$@, submitted on %2$@", bundle: .teacher, comment: "Attempt 30, submitted on 2025. Feb 6. at 18:21")
                return String.localizedStringWithFormat(format, title, $0)
            }

            return OptionItem(
                id: String(attempt.attempt),
                title: title,
                subtitle: subtitle,
                customAccessibilityLabel: accessibilityLabel
            )
        }
    }
}

extension NSNotification.Name {
    public static var SpeedGraderAttemptPickerChanged = NSNotification.Name("com.instructure.core.speedgrader-attempt-changed")
}

struct SpeedGraderAttemptChangeInfo {
    let attemptIndex: Int
    let userId: String
}
