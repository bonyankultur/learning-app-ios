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

/// A comment stands in the list from the moment that the person sends it. Until the server has it, the app has given it a number of its own.
extension SubmissionComment {
    private static let placeholderPrefix = "placeholder-"

    static func placeholderID(_ name: String) -> String { placeholderPrefix + name }

    /// The server does not have it yet.
    public var isOnItsWay: Bool { id.hasPrefix(Self.placeholderPrefix) }

    /// If the app has ended in the middle, nobody sends the comment any more. Its text is still a draft, and its files wait on the phone.
    /// Without this, the list would say for ever that it is being sent. But the system can still upload its files, and so long it stays.
    public static func removeLeftOver(env: AppEnvironment) {
        let uploadManager = env.uploadManager
        env.database.performWriteTask { client in
            let predicate = NSPredicate(format: "%K BEGINSWITH %@", #keyPath(SubmissionComment.id), placeholderPrefix)
            let comments: [SubmissionComment] = client.fetch(predicate)
            let leftOver = comments.filter { !$0.isStillSent(by: uploadManager) }
            guard !leftOver.isEmpty else { return }
            client.delete(leftOver)
            try? client.save()
        }
    }

    /// False for a comment that only looks so, because the app has ended in the middle.
    func isStillSent(by uploadManager: UploadManager) -> Bool {
        guard let batchID else { return false }
        return TextCommentsInProgress.contains(id) || uploadManager.isCommentOnItsWay(batchID: batchID)
    }

    /// The saved comments that go when the server has answered.
    /// - parameters:
    ///   - answer: What the server has. It does not know a comment that is on its way, and the list must still show that one.
    static func outdated(_ saved: [SubmissionComment], after answer: [APISubmissionComment], uploadManager: UploadManager) -> [SubmissionComment] {
        let savedIDs = Set(saved.map(\.id))
        var newOnes = answer.filter { !savedIDs.contains($0.id) }
        let oldestFirst = saved.sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
        return oldestFirst.filter { comment in
            guard comment.isStillSent(by: uploadManager) else { return !CommentsJustArrived.contains(comment) }
            // Two comments can have the same words. So a new one takes the place of only one of them.
            guard let index = comment.index(in: newOnes, uploadManager: uploadManager) else { return false }
            newOnes.remove(at: index)
            return true
        }
    }

    /// The comment with these words in the answer to its own request. Another person can have written the last one there. Nil if the server has
    /// changed the words.
    static func own(_ text: String, of authorID: String?, in answer: [APISubmissionComment], client: NSManagedObjectContext) -> APISubmissionComment? {
        let own = answer.filter { $0.author_id?.value == authorID && $0.comment == text }
        let newOne = own.last { comment in
            let saved: SubmissionComment? = client.first(where: #keyPath(SubmissionComment.id), equals: comment.id)
            return saved == nil
        }
        return newOne ?? own.last
    }

    /// The server can have the comment before the app hears it. The list must not show it twice then.
    private func index(in newComments: [APISubmissionComment], uploadManager: UploadManager) -> Int? {
        if TextCommentsInProgress.contains(id) {
            return newComments.firstIndex { $0.author_id?.value == authorID && $0.comment == comment }
        }
        let fileIDs = batchID.map(uploadManager.idsOfFiles) ?? []
        return newComments.firstIndex { $0.attachments?.contains { fileIDs.contains($0.id.value) } == true }
    }

    fileprivate var batchID: String? { isOnItsWay ? String(id.dropFirst(Self.placeholderPrefix.count)) : nil }
}

/// The numbers of the comments without files that this run of the app is sending.
enum TextCommentsInProgress {
    private static let lock = NSLock()
    private static var ids: Set<String> = []

    static func contains(_ id: String) -> Bool { lock.withLock { ids.contains(id) } }
    static func add(_ id: String) { lock.withLock { _ = ids.insert(id) } }
    static func remove(_ id: String) { lock.withLock { _ = ids.remove(id) } }
}

/// Own comments that the server has taken in the last minute. An answer to an older question can come after that and does not know them yet.
enum CommentsJustArrived {
    private static let lock = NSLock()
    private static var dates: [NSManagedObjectID: Date] = [:]

    static func add(_ comment: SubmissionComment) {
        // The number of a new object changes when it is saved, and another context would not find it.
        guard (try? comment.managedObjectContext?.obtainPermanentIDs(for: [comment])) != nil else { return }
        let id = comment.objectID
        lock.withLock {
            dates = dates.filter { isNew($0.value) }
            dates[id] = Clock.now
        }
    }

    static func contains(_ comment: SubmissionComment) -> Bool {
        let id = comment.objectID
        return lock.withLock { dates[id].map(isNew) == true }
    }

    /// Also after the clock of the phone was set back.
    private static func isNew(_ date: Date) -> Bool { abs(Clock.now.timeIntervalSince(date)) < 60 }
}

extension UploadManager {

    fileprivate func idsOfFiles(ofBatch batchID: String) -> Set<String> {
        let context = database.newBackgroundContext()
        return context.performAndWait {
            let files: [File] = context.fetch(predicate(userPredicate: .all, batchID: batchID))
            return Set(files.compactMap { $0.id })
        }
    }

    /// This run of the app sends the comment, or the system goes on with the upload of its files after the app was closed.
    func isCommentOnItsWay(batchID: String) -> Bool {
        if Self.commentsInProgress.isUploadInProgress(fileIDs: [batchID]) { return true }
        let context = database.newBackgroundContext()
        return context.performAndWait {
            let files: [File] = context.fetch(predicate(userPredicate: .all, batchID: batchID))
            // After a fault that ended the comment, all its files have the mark, also one that still goes up.
            return files.contains { $0.isUploading && $0.uploadError == nil }
        }
    }

    /// The list shows them until the server has the comment. Then the comment has files of its own.
    public func namesOfFiles(ofCommentOnItsWay comment: SubmissionComment) -> [String] {
        guard let batchID = comment.batchID else { return [] }
        let context = database.newBackgroundContext()
        return context.performAndWait {
            let files: [File] = context.fetch(
                NSPredicate(format: "%K == %@", #keyPath(File.batchID), batchID),
                sortDescriptors: [NSSortDescriptor(key: #keyPath(File.createdAt), ascending: true)]
            )
            return files.map(\.nameOnPhone)
        }
    }
}
