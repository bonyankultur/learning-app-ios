//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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
import Foundation
import SwiftUI

class SubmissionCommentListViewModel: ObservableObject {

    // MARK: - Outputs

    @Published private(set) var state: ScreenState = .loading
    @Published private(set) var contextColor: Color = Color(Brand.shared.primary)
    @Published private(set) var cellViewModels: [SubmissionCommentListCellViewModel] = []
    @Published private(set) var isCommentLibraryEnabled: Bool = false
    @Published private(set) var unsentComments: [UnsentComment] = []
    @Published private(set) var isNotUpdated = false

    // comment currently entered in comment input view
    let comment: CurrentValueSubject<String, Never>
    var commentCount: Int { allComments.count }

    // MARK: - Private variables

    private let assignment: Assignment
    private let latestSubmission: Submission
    private let currentUserId: String?

    private var submissions: [Submission] = []
    private var allComments: [SubmissionComment] = []
    private var selectedAttemptNumber: Int?
    private var isAssignmentEnhancementsEnabled = false

    private let contextColorPublisher: AnyPublisher<Color, Never>
    private let interactor: SubmissionCommentsInteractor
    private let commentLibraryViewModel: CommentLibraryViewModel
    private let commentFilter: SubmissionCommentFilter
    private let env: AppEnvironment
    private let draft: CommentDraft?
    private var subscriptions = Set<AnyCancellable>()

    private var attemptNumberForNewComment: Int? {
        isAssignmentEnhancementsEnabled ? selectedAttemptNumber : nil
    }

    // MARK: - Init

    init(
        assignment: Assignment,
        latestSubmission: Submission,
        latestAttemptNumber: Int?,
        currentUserId: String?,
        contextColor: AnyPublisher<Color, Never>,
        interactor: SubmissionCommentsInteractor,
        commentFilter: SubmissionCommentFilter = SubmissionCommentFilterLive(),
        scheduler: AnySchedulerOf<DispatchQueue> = .main,
        draft: CommentDraft? = nil,
        env: AppEnvironment
    ) {
        self.assignment = assignment
        self.latestSubmission = latestSubmission
        self.submissions = []

        self.selectedAttemptNumber = latestAttemptNumber
        self.currentUserId = currentUserId

        self.contextColorPublisher = contextColor
        self.interactor = interactor
        self.commentFilter = commentFilter
        self.env = env
        self.draft = draft

        let comment = CurrentValueSubject<String, Never>(draft?.text ?? "")
        self.comment = comment
        self.commentLibraryViewModel = CommentLibraryViewModel(comment: comment)

        comment
            .dropFirst()
            .removeDuplicates()
            .sink { draft?.keep($0) }
            .store(in: &subscriptions)

        contextColor.assign(to: &$contextColor)

        Publishers.CombineLatest4(
            interactor.getSubmissionAttempts(),
            interactor.getComments(),
            interactor.getIsAssignmentEnhancementsEnabled(),
            interactor.getIsCommentLibraryEnabled()
        )
        .map { [weak self] submissions, comments, isAssignmentEnhancementsEnabled, isCommentLibraryEnabled -> [SubmissionCommentListCellViewModel] in
            guard let self else { return [] }

            self.submissions = submissions
            self.allComments = comments
            self.isAssignmentEnhancementsEnabled = isAssignmentEnhancementsEnabled
            self.isCommentLibraryEnabled = isCommentLibraryEnabled

            return self.commentFilter
                .filterComments(
                    comments,
                    for: self.selectedAttemptNumber,
                    isAssignmentEnhancementsEnabled: isAssignmentEnhancementsEnabled
                )
                .map(self.commentViewModel)
        }
        .receive(on: scheduler)
        .sinkFailureOrValue(
            receiveFailure: { [weak self] _ in
                guard let self, cellViewModels.isEmpty else { return }
                state = .error
            },
            receiveValue: { [weak self] models in
                self?.state = models.isEmpty ? .empty : .data
                self?.cellViewModels = models
            }
        )
        .store(in: &subscriptions)

        interactor.getIsNotUpdated()
            .receive(on: scheduler)
            .assign(to: &$isNotUpdated)

        interactor.getUnsentComments()
            .receive(on: scheduler)
            .sink { [weak self] in self?.unsentComments = $0 }
            .store(in: &subscriptions)

        NotificationCenter.default.publisher(for: .SpeedGraderAttemptPickerChanged)
            .compactMap { $0.object as? SpeedGraderAttemptChangeInfo }
            .filter { [userID = latestSubmission.userID] in $0.userId == userID }
            .map { $0.attemptIndex }
            .sink { [weak self] in
                self?.updateComments(attempt: $0)
            }
            .store(in: &subscriptions)
    }

    // MARK: - Get comments

    private func updateComments(attempt: Int?) {
        selectedAttemptNumber = attempt
        guard state == .data || state == .empty else { return }

        let comments = commentFilter.filterComments(
            allComments,
            for: attempt,
            isAssignmentEnhancementsEnabled: isAssignmentEnhancementsEnabled
        )
        state = comments.isEmpty ? .empty : .data
        cellViewModels = comments.map(commentViewModel)
    }

    private func commentViewModel(comment: SubmissionComment) -> SubmissionCommentListCellViewModel {
        .init(
            comment: comment,
            assignment: assignment,
            submission: submissionForComment(comment),
            currentUserId: currentUserId,
            contextColor: contextColorPublisher,
            namesOfFilesOnTheirWay: env.uploadManager.namesOfFiles(ofCommentOnItsWay: comment),
            router: env.router
        )
    }

    private func submissionForComment(_ comment: SubmissionComment) -> Submission {
        // The one from the start can be gone after another page has loaded the hand-ins again.
        let result = submissions.first(where: { $0.attempt == comment.attempt })
            ?? (latestSubmission.managedObjectContext == nil ? submissions.max { $0.attempt < $1.attempt } : nil)
            ?? latestSubmission
        if result.assignment == nil, result.managedObjectContext != nil, result.managedObjectContext === assignment.managedObjectContext {
            result.assignment = assignment
        }
        return result
    }

    // MARK: - Send comment

    func sendTextComment(_ text: String, completion: @escaping (Result<String, Error>) -> Void) {
        // The page has emptied the field already. The draft stays until the comment has arrived.
        if comment.value.isEmpty { draft?.keep(text) }
        interactor.createTextComment(text, attemptNumber: attemptNumberForNewComment) { [draft] result in
            if result.isSuccess { draft?.didArrive(text) } else { draft?.didNotArrive(text) }
            completion(result.mapSendCommentResult())
        }
    }

    func sendMediaComment(type: MediaCommentType, url: URL, completion: @escaping (Result<String, Error>) -> Void) {
        interactor.createMediaComment(type: type, url: url, attemptNumber: attemptNumberForNewComment) { result in
            completion(result.mapSendCommentResult())
        }
    }

    func sendFileComment(batchId: String, completion: @escaping (Result<String, Error>) -> Void) {
        interactor.createFileComment(batchId: batchId, attemptNumber: attemptNumberForNewComment) { result in
            completion(result.mapSendCommentResult())
        }
    }

    func send(_ comment: UnsentComment, completion: @escaping (Result<String, Error>) -> Void) {
        interactor.createFileComment(batchId: comment.batchID, attemptNumber: comment.attempt) { result in
            completion(result.mapSendCommentResult())
        }
    }

    // MARK: - Navigation

    func presentCommentLibrary(sendAction: @escaping () -> Void, source: WeakViewController) {
        let vc = CoreHostingController(
            CommentLibraryScreen(
                viewModel: commentLibraryViewModel,
                contextColor: contextColor,
                sendAction: sendAction
            )
        )
        env.router.show(vc, from: source, options: .modal(isDismissable: true, embedInNav: true))
    }
}

private extension Result<Void, Error> {
    func mapSendCommentResult() -> Result<String, Error> {
        switch self {
        case .success:
            let successMessage = String(localized: "Comment sent successfully", bundle: .teacher)
            return .success(successMessage)
        case .failure(let error):
            if error.localizedDescription.isEmpty {
                let genericErrorMessage = String(localized: "Could not save the comment.", bundle: .teacher)
                return .failure(NSError.instructureError(genericErrorMessage))
            } else {
                return .failure(error)
            }
        }
    }
}
