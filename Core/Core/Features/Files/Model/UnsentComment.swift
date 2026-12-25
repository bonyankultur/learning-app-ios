//
// This file is part of a modified copy of Canvas.
// Copyright (C) 2026-present  The contributors of this copy.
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

import CoreData
import Foundation

extension Notification.Name {
    /// A comment with a file could not be sent, or the app tries again to send one.
    public static let unsentCommentsDidChange = Notification.Name("com.instructure.core.notification.unsentCommentsDidChange")
}

/// A comment with a file that the server did not get. The files stay on the phone, so the person can send the same comment again.
public struct UnsentComment: Equatable {
    public static var title: String { String(localized: "A comment with a file was not sent.", bundle: .core) }
    public static var retryTitle: String { String(localized: "Retry", bundle: .core) }
    /// For a comment that can not go out while the nightly download works for another account.
    public static var notPossibleNow: Error {
        NSError.instructureError(String(localized: "This is not possible right now. Try again in a while.", bundle: .core))
    }

    public let batchID: String
    public let attempt: Int?

    public init(batchID: String, attempt: Int?) {
        self.batchID = batchID
        self.attempt = attempt
    }
}

extension File {
    var isPartOfComment: Bool {
        guard case .submissionComment? = context else { return false }
        return true
    }
}

extension UploadManager {

    /// The unsent comments of the person on the screen about the work of one student, the oldest first.
    ///
    /// They come from the database, so they are still there when the person comes back to the page later.
    public func unsentComments(courseID: String, assignmentID: String, userID: String) -> [UnsentComment] {
        guard let session = environment.currentSession else { return [] }
        let predicate = NSPredicate(
            format: "%K == %@ AND %K != nil AND %K != nil",
            #keyPath(File.userID), session.userID,
            #keyPath(File.uploadError),
            #keyPath(File.batchID)
        )
        let oldestFirst = [NSSortDescriptor(key: #keyPath(File.createdAt), ascending: true)]
        let context = database.newBackgroundContext()

        return context.performAndWait {
            let files: [File] = context.fetch(predicate, sortDescriptors: oldestFirst)
            var comments: [UnsentComment] = []

            for file in files {
                guard let user = file.user, user == session, let batchID = file.batchID,
                      case let .submissionComment(fileCourseID, fileAssignmentID, fileUserID, attempt)? = file.context,
                      fileCourseID == courseID, fileAssignmentID == assignmentID, fileUserID == userID,
                      !comments.contains(where: { $0.batchID == batchID })
                else { continue }
                comments.append(UnsentComment(batchID: batchID, attempt: attempt))
            }
            return comments
        }
    }

    func markCommentAsUnsent(batchID: String, error: Error?, isStoppedByLogin: Bool = false) {
        let message = error?.localizedDescription ?? String(localized: "There was an unexpected error. Please try again.", bundle: .core)
        let context = database.newBackgroundContext()
        setCommentError(message, batchID: batchID, in: context)
        guard isStoppedByLogin else { return }
        context.performAndWait {
            let files: [File] = context.fetch(predicate(userPredicate: .all, batchID: batchID))
            files.forEach { UnsentWorkFolder.shared.setStoppedByLogin(true, for: $0) }
        }
    }

    /// Keeps a comment that can not go out now. Its page shows it with the button to try again.
    func postponeComment(batchID: String, context uploadContext: FileUploadContext) {
        let context = database.newBackgroundContext()
        context.performAndWait {
            let files: [File] = context.fetch(predicate(userPredicate: .all, batchID: batchID))
            files.forEach { $0.context = uploadContext }
            try? context.save()
        }
        markCommentAsUnsent(batchID: batchID, error: UnsentComment.notPossibleNow)
    }

    /// The server has the comment, so the phone forgets it.
    func removeSentComment(batchID: String) {
        let context = database.newBackgroundContext()
        context.performAndWait {
            let files: [File] = context.fetch(predicate(userPredicate: .all, batchID: batchID))
            files.compactMap { $0.localFileURL }.forEach { try? UnsentWorkFolder.shared.remove($0) }
            context.delete(files)
            try? context.save()
        }
    }

    /// Takes the fault of the last try away, so that it does not count for the new one.
    /// - returns: False if this is the first try.
    func prepareCommentForRetry(batchID: String) -> Bool {
        // The observers of the files read this context, and they must not see the old fault.
        setCommentError(nil, batchID: batchID, in: viewContext)
    }

    @discardableResult
    private func setCommentError(_ message: String?, batchID: String, in context: NSManagedObjectContext) -> Bool {
        let hadError = context.performAndWait {
            let files: [File] = context.fetch(predicate(userPredicate: .all, batchID: batchID))
            let hadError = files.containsError
            guard message != nil || hadError else { return false }
            files.forEach { UnsentWorkFolder.shared.setStoppedByLogin(false, for: $0) }
            files.forEach { $0.uploadError = message }
            try? context.save()
            return hadError
        }
        NotificationCenter.default.post(name: .unsentCommentsDidChange, object: nil)
        return hadError
    }

    /// The login of the person who started an upload. Another person can be on the screen when the upload ends.
    /// - returns: Nil if that person has logged out.
    func api(of user: File.User) -> API? {
        if let session = environment.currentSession, user == session {
            return environment.api
        }
        return LoginSession.sessions.first { user == $0 }.map { API($0) }
    }
}
