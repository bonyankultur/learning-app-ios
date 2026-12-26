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
import Foundation

protocol SubmissionCommentsInteractor: AnyObject {
    func getSubmissionAttempts() -> AnyPublisher<[Submission], Error>
    func getComments() -> AnyPublisher<[SubmissionComment], Error>
    /// The last question for the comments failed. The saved ones stay all the same.
    func getIsNotUpdated() -> AnyPublisher<Bool, Never>
    func getIsAssignmentEnhancementsEnabled() -> AnyPublisher<Bool, Error>
    func getIsCommentLibraryEnabled() -> AnyPublisher<Bool, Error>
    func getUnsentComments() -> AnyPublisher<[UnsentComment], Never>

    func createTextComment(_ text: String, attemptNumber: Int?, completion: @escaping (Result<Void, Error>) -> Void)
    func createMediaComment(type: MediaCommentType, url: URL, attemptNumber: Int?, completion: @escaping (Result<Void, Error>) -> Void)
    func createFileComment(batchId: String, attemptNumber: Int?, completion: @escaping (Result<Void, Error>) -> Void)
}

final class SubmissionCommentsInteractorLive: SubmissionCommentsInteractor {

    // MARK: - Private properties

    private let courseId: String
    private let assignmentId: String
    private let submissionUserId: String
    private let isGroupAssignment: Bool

    private let env: AppEnvironment

    private let localSubmissionsStore: ReactiveStore<GetSubmissionAttemptsLocal>
    // A failed question for one of these must not take the comments away.
    private let submissionCommentsStore: SavedDataStore<GetSubmissionComments>
    private let featureFlagsStore: SavedDataStore<GetEnabledFeatureFlags>
    private let userSettingsStore: SavedDataStore<GetUserSettings>
    private var subscriptions = Set<AnyCancellable>()

    // MARK: - Init

    init(
        courseId: String,
        assignmentId: String,
        submissionUserId: String,
        isGroupAssignment: Bool,
        env: AppEnvironment
    ) {
        self.courseId = courseId
        self.assignmentId = assignmentId
        self.submissionUserId = submissionUserId
        self.isGroupAssignment = isGroupAssignment
        self.env = env

        localSubmissionsStore = ReactiveStore(
            useCase: GetSubmissionAttemptsLocal(
                assignmentId: assignmentId,
                userId: submissionUserId
            ),
            environment: env
        )

        submissionCommentsStore = SavedDataStore(ReactiveStore(
            useCase: GetSubmissionComments(
                context: .course(courseId),
                assignmentID: assignmentId,
                userID: submissionUserId
            ),
            environment: env
        ))

        featureFlagsStore = SavedDataStore(ReactiveStore(
            useCase: GetEnabledFeatureFlags(context: .course(courseId)),
            environment: env
        ))

        userSettingsStore = SavedDataStore(ReactiveStore(
            useCase: GetUserSettings(userID: "self")
        ))

        SubmissionComment.removeLeftOver(env: env)
    }

    // MARK: - Get methods

    func getSubmissionAttempts() -> AnyPublisher<[Submission], Error> {
        localSubmissionsStore
            .getEntities(keepObservingDatabaseChanges: true)
            .eraseToAnyPublisher()
    }

    func getComments() -> AnyPublisher<[SubmissionComment], Error> {
        let comments = submissionCommentsStore
            .entities()
            .setFailureType(to: Error.self)
            .eraseToAnyPublisher()
        askServerForNewComments()
        return comments
    }

    func getIsNotUpdated() -> AnyPublisher<Bool, Never> {
        submissionCommentsStore.error
            .map { $0 != nil }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    /// The saved comments show at once. A comment can have come since, also an own one whose answer the app did not get. An old list asks
    /// the server by itself.
    private func askServerForNewComments() {
        GetSubmissionComments(context: .course(courseId), assignmentID: assignmentId, userID: submissionUserId)
            .hasCacheExpired(environment: env)
            .filter { hasExpired in !hasExpired }
            .flatMap { [submissionCommentsStore] _ in submissionCommentsStore.refresh() }
            .sink { _ in }
            .store(in: &subscriptions)
    }

    func getIsAssignmentEnhancementsEnabled() -> AnyPublisher<Bool, Error> {
        featureFlagsStore
            .entities()
            .map { $0.isFeatureFlagEnabled(.assignmentEnhancements) }
            .setFailureType(to: Error.self)
            .eraseToAnyPublisher()
    }

    func getIsCommentLibraryEnabled() -> AnyPublisher<Bool, Error> {
        userSettingsStore
            .entities()
            .map { $0.first?.commentLibrarySuggestionsEnabled ?? false }
            .setFailureType(to: Error.self)
            .eraseToAnyPublisher()
    }

    func getUnsentComments() -> AnyPublisher<[UnsentComment], Never> {
        NotificationCenter.default
            .publisher(for: .unsentCommentsDidChange)
            .map { _ in () }
            .prepend(())
            .map { [env, courseId, assignmentId, submissionUserId] in
                env.uploadManager.unsentComments(courseID: courseId, assignmentID: assignmentId, userID: submissionUserId)
            }
            .eraseToAnyPublisher()
    }

    // MARK: - Create comment

    func createTextComment(
        _ text: String,
        attemptNumber: Int?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        // FIXME: Comment is displayed as Sent instantly, regardless of the response.
        //        It was like this before.
        //        Consider displaying it after success only, showing some spinner in the meantime or display the message dimmed until success and roll back if not.
        CreateTextComment(
            env: env,
            courseID: courseId,
            assignmentID: assignmentId,
            userID: submissionUserId,
            isGroup: isGroupAssignment,
            text: text,
            attempt: attemptNumber
        ).fetch { comment, error in
            completion(.init(comment: comment, error: error))
        }
    }

    func createMediaComment(
        type: MediaCommentType,
        url: URL,
        attemptNumber: Int?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        // Our Canvas has no media service, so a recorded comment is sent as an attached file.
        do {
            let comment = FileUploadContext.submissionComment(
                courseID: courseId,
                assignmentID: assignmentId,
                userID: submissionUserId,
                attempt: attemptNumber
            )
            let batchId = try env.uploadManager.addRecordedComment(type: type, url: url, context: comment)
            createFileComment(batchId: batchId, attemptNumber: attemptNumber, completion: completion)
        } catch {
            completion(.failure(error))
        }
    }

    func createFileComment(
        batchId: String,
        attemptNumber: Int?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        UploadFileComment(
            env: env,
            courseID: courseId,
            assignmentID: assignmentId,
            userID: submissionUserId,
            isGroup: isGroupAssignment,
            batchID: batchId,
            attempt: attemptNumber
        ).fetch { [env, courseId, assignmentId, submissionUserId] comment, error in
            if error != nil || comment == nil, let unsent = env.uploadManager.unsentComment(
                batchID: batchId, courseID: courseId, assignmentID: assignmentId, userID: submissionUserId
            ) {
                return completion(.failure(CommentWaitsInRow(comment: unsent)))
            }
            completion(.init(comment: comment, error: error))
        }
    }
}

/// The row with the button to try again shows this comment already, so the page says nothing more.
struct CommentWaitsInRow: LocalizedError {
    let comment: UnsentComment

    var errorDescription: String? { comment.text }
}

private extension Result<Void, Error> {
    init(comment: SubmissionComment?, error: Error?) {
        if let error {
            self = .failure(error)
        } else if comment == nil {
            self = .failure(NSError.instructureError(""))
        } else {
            self = .success
        }
    }
}
