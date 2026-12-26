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

public class CreateTextComment {
    let env: AppEnvironment
    let assignmentID: String
    var callback: (SubmissionComment?, Error?) -> Void = { _, _ in }
    let courseID: String
    let isGroup: Bool
    var placeholderID: String?
    let text: String
    let attempt: Int?
    let userID: String
    var task: APITask?
    /// The login and the database of the person who has written the comment. The account can change before the answer comes.
    private lazy var api: API = env.api
    private lazy var database = env.database
    private var writerID: String?

    private static var placeholderSuffix = 1

    public init(
        env: AppEnvironment,
        courseID: String,
        assignmentID: String,
        userID: String,
        isGroup: Bool,
        text: String,
        attempt: Int?
    ) {
        self.env = env
        self.assignmentID = assignmentID
        self.courseID = courseID
        self.isGroup = isGroup
        self.text = text
        self.attempt = attempt
        self.userID = userID
    }

    public func cancel() {
        task?.cancel()
    }

    public func fetch(_ callback: @escaping (SubmissionComment?, Error?) -> Void) {
        self.callback = callback
        // It would go out in the name of the other account.
        guard !AppEnvironment.shared.isBusyForAnotherAccount else { return callback(nil, UnsentComment.notPossibleNow) }
        _ = (api, database)
        savePlaceholder()
    }

    func savePlaceholder() {
        guard let session = env.currentSession else {
            return self.callback(nil, NSError.internalError()) // There should always be a current user.
        }
        database.performWriteTask { client in
            self.writerID = session.userID
            let placeholder: SubmissionComment = client.insert()
            placeholder.assignmentID = self.assignmentID
            placeholder.authorAvatarURL = session.userAvatarURL
            placeholder.authorID = session.userID
            placeholder.authorName = session.userName
            placeholder.comment = self.text
            placeholder.createdAt = Date()
            placeholder.id = SubmissionComment.placeholderID("\(CreateTextComment.placeholderSuffix)")
            TextCommentsInProgress.add(placeholder.id)
            placeholder.userID = self.userID
            if let attempt = self.attempt {
                placeholder.attemptFromAPI = NSNumber(value: attempt)
            }
            do {
                try client.save()
                self.placeholderID = placeholder.id
                CreateTextComment.placeholderSuffix += 1
                self.putComment()
            } catch {
                self.callback(nil, error)
            }
        }
    }

    private func removePlaceholder() {
        guard let placeholderID else { return }
        self.placeholderID = nil
        database.performWriteTask { client in
            defer { TextCommentsInProgress.remove(placeholderID) }
            let placeholder: SubmissionComment? = client.first(where: #keyPath(SubmissionComment.id), equals: placeholderID)
            guard let placeholder else { return }
            client.delete(placeholder)
            try? client.save()
        }
    }

    func putComment() {
        let body = PutSubmissionGradeRequest.Body(comment: .init(text: text, forGroup: isGroup, attempt: attempt))
        task = api.makeRequest(PutSubmissionGradeRequest(courseID: courseID, assignmentID: assignmentID, userID: userID, body: body)) { data, _, error in
            self.task = nil
            guard error == nil, let submission = data, let comments = submission.submission_comments, let last = comments.last else {
                // Without this, the list shows a comment that looks sent.
                if error != nil {
                    self.removePlaceholder()
                } else if let id = self.placeholderID {
                    TextCommentsInProgress.remove(id)
                }
                return self.callback(nil, error)
            }
            self.database.performWriteTask { client in
                let own = SubmissionComment.own(self.text, of: self.writerID, in: comments, client: client)
                    // The server can change the words. Without this, the last comment of another person would take the place of the own one.
                    ?? comments.last { $0.author_id?.value == self.writerID }
                let comment = SubmissionComment.save(own ?? last, for: submission, replacing: self.placeholderID, in: client)
                var e: Error?
                defer {
                    if let id = self.placeholderID { TextCommentsInProgress.remove(id) }
                    self.callback(comment, e)
                }
                do {
                    try client.save()
                } catch {
                    e = error
                }
            }
        }
    }
}
