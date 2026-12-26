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
    /// The comment has arrived, but the server has left these files out. Empty if the comment itself is missing.
    public let missingFileNames: [String]
    public let fileCount: Int
    /// The row says it. The button to try again stays all the same: the phone can have the only copy, and the other files wait too.
    let isTooLarge: Bool

    public init(batchID: String, attempt: Int?, missingFileNames: [String] = [], fileCount: Int = 1, isTooLarge: Bool = false) {
        self.batchID = batchID
        self.attempt = attempt
        self.missingFileNames = missingFileNames
        self.fileCount = fileCount
        self.isTooLarge = isTooLarge
    }

    public var text: String {
        isTooLarge ? "\(whatFailed) \(KeptReason.tooLarge.text)" : whatFailed
    }

    private var whatFailed: String {
        let names = missingFileNames.joined(separator: ", ")
        switch missingFileNames.count {
        case 0 where fileCount > 1:
            return String.localizedStringWithFormat(String(localized: "A comment with %lld files was not sent.", bundle: .core), fileCount)
        case 0: return Self.title
        case 1: return String.localizedStringWithFormat(String(localized: "One file was not included: %@.", bundle: .core), names)
        default:
            let format = String(localized: "%1$lld files were not included: %2$@.", bundle: .core)
            return String.localizedStringWithFormat(format, missingFileNames.count, names)
        }
    }

    var buttonTitle: String {
        switch missingFileNames.count {
        case 0: Self.retryTitle
        case 1: String(localized: "Send the file again", bundle: .core)
        default: String(localized: "Send the files again", bundle: .core)
        }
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
            // One file can be refused while the system still uploads another one. The person can only try again when all have ended.
            let filesOnTheirWay: [File] = context.fetch(NSPredicate(
                format: "%K == %@ AND %K != nil AND %K == nil",
                #keyPath(File.userID), session.userID,
                #keyPath(File.taskID),
                #keyPath(File.uploadError)
            ))
            let batchesOnTheirWay = Set(filesOnTheirWay.compactMap { $0.batchID })
            let missingFiles = Dictionary(grouping: files.filter { $0.missingFiles != nil }) { $0.batchID }

            for file in files {
                guard let user = file.user, user == session, let batchID = file.batchID,
                      case let .submissionComment(fileCourseID, fileAssignmentID, fileUserID, attempt)? = file.context,
                      fileCourseID == courseID, fileAssignmentID == assignmentID, fileUserID == userID,
                      !batchesOnTheirWay.contains(batchID), !comments.contains(where: { $0.batchID == batchID })
                else { continue }
                let names = missingFiles[batchID]?.map(\.nameOnPhone) ?? []
                let filesOfComment = files.filter { $0.batchID == batchID }
                comments.append(UnsentComment(
                    batchID: batchID,
                    attempt: attempt,
                    missingFileNames: names,
                    fileCount: filesOfComment.count,
                    isTooLarge: filesOfComment.contains { KeptReason(uploadError: $0.uploadError) == .tooLarge }
                ))
            }
            return comments
        }
    }

    /// The row on the page for a comment that has just failed. It says what happened and has the button to try again, so the page shows
    /// nothing more. Nil if nothing of the comment waits on the phone.
    public func unsentComment(batchID: String, courseID: String, assignmentID: String, userID: String) -> UnsentComment? {
        unsentComments(courseID: courseID, assignmentID: assignmentID, userID: userID).first { $0.batchID == batchID }
    }

    func markCommentAsUnsent(batchID: String, error: Error?, isStoppedByLogin: Bool = false) {
        let message = error?.textForPerson ?? String(localized: "There was an unexpected error. Please try again.", bundle: .core)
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

    /// The server has the comment, so the phone forgets it. Only a file that is not in the comment stays, and its page shows it.
    func finishComment(batchID: String, answer: APISubmission) {
        let context = database.newBackgroundContext()
        let hasMissingFiles = context.performAndWait { () -> Bool in
            let files: [File] = context.fetch(predicate(userPredicate: .all, batchID: batchID))
            // Without its copy, nobody can send a file again.
            let missing = MissingFiles.leftOut(of: files, in: answer.submission_comments ?? []).filter { file in
                file.localFileURL.map { FileManager.default.fileExists(atPath: $0.path) } == true
            }
            guard !missing.isEmpty else { return false }
            for file in files {
                guard missing.contains(file) else {
                    if let url = file.localFileURL { try? UnsentWorkFolder.shared.remove(url) }
                    context.delete(file)
                    continue
                }
                // Without its number, the file goes out again at the next try.
                file.id = nil
                file.taskID = nil
                file.uploadError = MissingFiles(
                    arrived: files.count - missing.count,
                    sent: files.count,
                    name: file.nameOnPhone
                ).uploadError
            }
            try? context.save()
            return true
        }
        guard hasMissingFiles else { return removeSentComment(batchID: batchID) }
        NotificationCenter.default.post(name: .unsentCommentsDidChange, object: nil)
    }

    /// The person does not want to send it any more.
    public func removeUnsentComment(_ comment: UnsentComment) {
        removeSentComment(batchID: comment.batchID)
        NotificationCenter.default.post(name: .unsentCommentsDidChange, object: nil)
    }

    /// If the rest of this comment has arrived already.
    func hasMissingFiles(batchID: String) -> Bool {
        let context = database.newBackgroundContext()
        return context.performAndWait {
            let files: [File] = context.fetch(predicate(userPredicate: .all, batchID: batchID))
            return files.contains { $0.missingFiles != nil }
        }
    }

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
