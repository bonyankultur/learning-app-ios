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

/// The database of one account that did not open, for example because it is broken. It is never deleted at once, because a hand-in from the share
/// sheet can wait in it, and nothing else knows for which task its files are.
///
/// It lies in the folder that a logout deletes, together with the database in use. So nothing of a person stays here longer than the person.
struct AsideAccountDatabase {
    private static let tryingMarks = ["trying", "trying again"]
    private static let toldMark = "told"
    private static let longestTime: TimeInterval = 30 * 24 * 60 * 60

    /// The one in use.
    private let database: URL
    private var folder: URL { database.deletingLastPathComponent().appendingPathComponent("Database.aside", isDirectory: true) }

    init(database: URL) {
        self.database = database
    }

    /// Nil if there is none.
    var url: URL? {
        let url = folder.appendingPathComponent(UnsentWorkFolder.databaseParts[0], isDirectory: false)
        return exists(url) ? url : nil
    }

    // MARK: - Set aside

    /// There is one at most, or a database that breaks at each start would fill the phone. The FIRST one stays: it has the work of the time before
    /// the fault. One that breaks soon after it was new and nearly empty.
    /// - returns: False if this is not possible. Then nothing has changed.
    func setAside() -> Bool {
        let parts = UnsentWorkFolder.databaseParts
        let place = database.deletingLastPathComponent()
        removeIfOld()
        guard url == nil else {
            parts.forEach { try? FileManager.default.removeItem(at: place.appendingPathComponent($0)) }
            return !exists(database)
        }

        do {
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for part in parts where exists(place.appendingPathComponent(part)) {
                try FileManager.default.moveItem(at: place.appendingPathComponent(part), to: folder.appendingPathComponent(part))
            }
            return true
        } catch {
            for part in parts where exists(folder.appendingPathComponent(part)) {
                try? FileManager.default.moveItem(at: folder.appendingPathComponent(part), to: place.appendingPathComponent(part))
            }
            return false
        }
    }

    // MARK: - Take back

    /// Puts the hand-ins that wait into the database in use, with an error, so that the person sees them and can try again. Then the old database
    /// goes. If it still does not open, it stays for thirty days, and the person hears once that a file was not sent.
    /// - parameters:
    ///   - hasFilesOfNobody: True if a shared file is on the phone that no account knows.
    ///   - didFindHandIn: Gets one of the hand-ins that are back.
    ///   - didLoseFile: The app cannot say for which task the file was.
    func takeBackHandIns(
        to context: NSManagedObjectContext,
        hasFilesOfNobody: () -> Bool,
        didFindHandIn: (_ courseID: String, _ assignmentID: String) -> Void,
        didLoseFile: () -> Void
    ) {
        removeIfOld()
        guard let url else { return }

        // A broken database can also end the app, and then the mark stays. After two such tries the app leaves this one alone.
        let marks = Self.tryingMarks.map { folder.appendingPathComponent($0, isDirectory: false) }
        if let mark = marks.first(where: { !exists($0) }), (try? Data().write(to: mark)) != nil {
            let handIns = waitingHandIns(inDatabaseAt: url)
            if let handIns, insert(handIns, to: context) {
                try? FileManager.default.removeItem(at: folder)
                if let first = handIns.first { didFindHandIn(first.courseID, first.assignmentID) }
                return
            }
            marks.forEach { try? FileManager.default.removeItem(at: $0) }
        }

        let told = folder.appendingPathComponent(Self.toldMark, isDirectory: false)
        guard !exists(told), hasFilesOfNobody() else { return }
        try? Data().write(to: told)
        didLoseFile()
    }

    private struct HandIn {
        struct Item {
            let url: URL
            let size: Int
            let apiID: String?
        }

        let courseID: String
        let assignmentID: String
        let assignmentName: String
        let comment: String?
        let isGroupComment: Bool
        let items: [Item]
    }

    /// - returns: Nil if the database does not open or gives no answer.
    private func waitingHandIns(inDatabaseAt url: URL) -> [HandIn]? {
        let container = NSPersistentContainer(name: "Database", managedObjectModel: .core)
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: url)]
        var isOpen = false
        container.loadPersistentStores { _, error in isOpen = error == nil }
        guard isOpen else { return nil }
        defer {
            let coordinator = container.persistentStoreCoordinator
            coordinator.persistentStores.forEach { try? coordinator.remove($0) }
        }

        let context = container.newBackgroundContext()
        return context.performAndWait { () -> [HandIn]? in
            let request = NSFetchRequest<FileSubmission>(entityName: String(describing: FileSubmission.self))
            request.predicate = NSPredicate(
                format: "%K == NO AND %K == NO",
                #keyPath(FileSubmission.isSubmitted),
                #keyPath(FileSubmission.isHiddenOnDashboard)
            )
            return try? context.fetch(request).map { handIn in
                HandIn(
                    courseID: handIn.courseID,
                    assignmentID: handIn.assignmentID,
                    assignmentName: handIn.assignmentName,
                    comment: handIn.comment,
                    isGroupComment: handIn.isGroupComment,
                    items: handIn.files.map { .init(url: $0.localFileURL, size: $0.fileSize, apiID: $0.apiID) }
                )
            }
        }
    }

    private func insert(_ handIns: [HandIn], to context: NSManagedObjectContext) -> Bool {
        context.performAndWait {
            let error = String(localized: "There was an unexpected error. Please try again.", bundle: .core)
            for handIn in handIns {
                let new: FileSubmission = context.insert()
                new.courseID = handIn.courseID
                new.assignmentID = handIn.assignmentID
                new.assignmentName = handIn.assignmentName
                new.comment = handIn.comment
                new.isGroupComment = handIn.isGroupComment
                new.files = Set(handIn.items.map { item in
                    let newItem: FileUploadItem = context.insert()
                    newItem.localFileURL = item.url
                    newItem.fileSize = item.size
                    newItem.bytesToUpload = item.size
                    newItem.apiID = item.apiID
                    // An upload that was on its way has lost its place in the database.
                    if item.apiID == nil { newItem.uploadError = error }
                    return newItem
                })
                if handIn.items.allSatisfy({ $0.apiID != nil }) { new.submissionError = error }
            }
            do {
                try context.save()
                return true
            } catch {
                context.rollback()
                return false
            }
        }
    }

    // MARK: - Private helpers

    private func removeIfOld() {
        // The folder has the date when the database was set aside.
        guard let date = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate,
              Clock.now.timeIntervalSince(date) > Self.longestTime
        else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}
