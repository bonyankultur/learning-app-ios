//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import Foundation
import CoreData

public class UploadFileComment {
    let env: AppEnvironment
    let assignmentID: String
    var callback: (SubmissionComment?, Error?) -> Void = { _, _ in }
    let courseID: String
    let isGroup: Bool
    let batchID: String
    var files: UploadManager.Store?
    var placeholderID: String?
    let userID: String
    let attempt: Int?
    var task: APITask?
    lazy var context = env.database.newBackgroundContext()
    var uploadContext: FileUploadContext {
        return .submissionComment(courseID: courseID, assignmentID: assignmentID, userID: userID, attempt: attempt)
    }
    private var isRetry = false
    /// Empty for a new comment. A comment with only the files that the server has left out says so.
    private var text = ""
    private var sender: File.User?

    public init(
        env: AppEnvironment,
        courseID: String,
        assignmentID: String,
        userID: String,
        isGroup: Bool,
        batchID: String,
        attempt: Int?
    ) {
        self.env = env
        self.assignmentID = assignmentID
        self.courseID = courseID
        self.isGroup = isGroup
        self.userID = userID
        self.batchID = batchID
        self.attempt = attempt
    }

    public func cancel() {
        UploadManager.commentsInProgress.removeTasks(fileIDs: [batchID])
        task?.cancel()
        env.uploadManager.cancel(batchID: batchID)
    }

    public func fetch(_ callback: @escaping (SubmissionComment?, Error?) -> Void) {
        self.callback = callback
        guard !AppEnvironment.shared.isBusyForAnotherAccount else {
            env.uploadManager.postponeComment(batchID: batchID, context: uploadContext)
            return callback(nil, UnsentComment.notPossibleNow)
        }
        if env.uploadManager.hasMissingFiles(batchID: batchID) { text = String(localized: "[Attached file]", bundle: .core) }
        UploadManager.commentsInProgress.addTasks(fileIDs: [batchID])
        isRetry = env.uploadManager.prepareCommentForRetry(batchID: batchID)
        files = env.uploadManager.subscribe(batchID: batchID) {
            guard let files = self.files, !files.isEmpty else { return }
            if files.allSatisfy({ $0.isUploaded }) == true {
                self.files = nil
                self.putComment(files: files)
                return
            }

            if let error = files.compactMap({ $0.uploadError }).first {
                self.files = nil
                self.fail(NSError.instructureError(error))
                return
            }
        }
        sender = files?.first?.user
        savePlaceholder()
    }

    func savePlaceholder() {
        guard let session = env.currentSession else {
            UploadManager.commentsInProgress.removeTasks(fileIDs: [batchID])
            return self.callback(nil, NSError.internalError()) // There should always be a current user.
        }
        context.performAndWait {
            let id = SubmissionComment.placeholderID(self.batchID)
            // The one of the last try can still be there.
            let old: SubmissionComment? = self.context.first(where: #keyPath(SubmissionComment.id), equals: id)
            let placeholder: SubmissionComment = old ?? self.context.insert()
            placeholder.assignmentID = self.assignmentID
            placeholder.authorAvatarURL = session.userAvatarURL
            placeholder.authorID = session.userID
            placeholder.authorName = session.userName
            placeholder.comment = self.text.nilIfEmpty ?? String(localized: "See attached files.", bundle: .core)
            placeholder.createdAt = Date()
            placeholder.id = id
            placeholder.userID = self.userID
            if let attempt = self.attempt {
                placeholder.attemptFromAPI = NSNumber(value: attempt)
            }
            do {
                try self.context.save()
                self.placeholderID = placeholder.id
            } catch {
                self.callback(nil, error)
            }
        }
        sendFiles()
    }

    private func sendFiles() {
        guard isRetry else {
            return env.uploadManager.upload(batch: batchID, to: uploadContext)
        }
        // The server keeps the files that it got. Only the others go out again.
        if let files, !files.isEmpty, files.allSatisfy({ $0.isUploaded }) {
            self.files = nil
            putCommentIfMissing(fileIDs: files.compactMap { $0.id })
        } else {
            env.uploadManager.retry(batchID: batchID)
        }
    }

    /// The server can have the comment, and only its answer did not come. Then it must not get it a second time.
    private func putCommentIfMissing(fileIDs: [String]) {
        guard let api = sender.map({ env.uploadManager.api(of: $0) }) ?? env.api else { return fail(nil) }
        let request = GetSubmissionRequest(context: .course(courseID), assignmentID: assignmentID, userID: userID)
        task = api.makeRequest(request) { submission, response, error in
            self.task = nil
            guard error == nil, let submission else {
                if HandInAnswer(refusal: response) == .isMissing { return self.putComment(fileIDs: fileIDs) }
                return self.fail(error, isStoppedByLogin: api.refreshTokenInteractor.isStoppedByLogin(response))
            }
            let comment = submission.submission_comments?.first { comment in
                let attachmentIDs = Set(comment.attachments?.map(\.id.value) ?? [])
                // It can be there without some of the files.
                return !attachmentIDs.isEmpty && attachmentIDs.isSubset(of: fileIDs)
            }
            guard let comment else { return self.putComment(fileIDs: fileIDs) }
            self.finish(with: comment, for: submission)
        }
    }

    private func putComment(files: UploadManager.Store) {
        putComment(fileIDs: files.compactMap { $0.id })
    }

    func putComment(fileIDs: [String]) {
        // Another person can have logged in since the start, and the comment must not go out in their name.
        guard let api = sender.map({ env.uploadManager.api(of: $0) }) ?? env.api else {
            return fail(nil)
        }
        let body = PutSubmissionGradeRequest.Body(comment: .init(fileIDs: fileIDs, text: text, forGroup: isGroup, attempt: attempt))
        task = api.makeRequest(PutSubmissionGradeRequest(courseID: courseID, assignmentID: assignmentID, userID: userID, body: body)) { data, response, error in
            self.task = nil
            let comments = data?.submission_comments ?? []
            // The last one can be of another person.
            let ownComment = comments.last { comment in comment.attachments?.contains { fileIDs.contains($0.id.value) } == true }
            guard error == nil, let submission = data, let comment = ownComment ?? comments.last else {
                return self.fail(error, isStoppedByLogin: api.refreshTokenInteractor.isStoppedByLogin(response))
            }
            self.finish(with: comment, for: submission)
        }
    }

    private func finish(with comment: APISubmissionComment, for submission: APISubmission) {
        env.uploadManager.finishComment(batchID: batchID, answer: submission)
        context.performAndWait {
            let comment = SubmissionComment.save(comment, for: submission, replacing: self.placeholderID, in: self.context)
            var e: Error?
            defer {
                // Only now. A list that opens before the save would take the comment for one that nobody sends.
                UploadManager.commentsInProgress.removeTasks(fileIDs: [self.batchID])
                self.callback(comment, e)
            }
            do {
                try self.context.save()
            } catch {
                e = error
            }
        }
    }

    /// Without this, the list shows a comment that looks sent.
    private func fail(_ error: Error?, isStoppedByLogin: Bool? = nil) {
        UploadManager.commentsInProgress.removeTasks(fileIDs: [batchID])
        context.performAndWait {
            let id = placeholderID
            let placeholder: SubmissionComment? = id.flatMap { context.first(where: #keyPath(SubmissionComment.id), equals: $0) }
            guard let placeholder else { return }
            context.delete(placeholder)
            try? context.save()
        }
        placeholderID = nil
        // Without an answer here, the upload of a file has failed, and it has set the mark itself.
        let isStopped = isStoppedByLogin ?? env.uploadManager.isStoppedByLogin(batchID: batchID)
        env.uploadManager.markCommentAsUnsent(batchID: batchID, error: error, isStoppedByLogin: isStopped)
        callback(nil, error)
    }
}
