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

/// The databases of one account that did not open, for example because they are broken. A hand-in from the share sheet can wait in one, and nothing
/// else knows for which task its files are. So no start deletes one.
///
/// They lie in the folder that a logout deletes, together with the database in use. So nothing of a person stays here longer than the person.
struct AsideAccountDatabase {
    /// With more of them, a database that breaks at each start would fill the phone, see `setAside`.
    static let mostDatabases = 3
    private static let prefix = "Database.aside-"
    private static let movingPrefix = "Database.moving-"
    private static let tryingMarks = ["trying", "trying again"]
    /// The start of the own account has tried it, also with an update of its model. For other accounts it counts as gone then.
    private static let brokenMark = "does not open"
    /// The person has heard of it, or there is nothing to tell.
    private static let settledMark = "settled"
    private static let longestTime: TimeInterval = 30 * 24 * 60 * 60
    /// The database itself is the last one. Where it is, all parts are.
    private static let parts = Array(UnsentWorkFolder.databaseParts.reversed())

    /// The one in use.
    private let database: URL
    private var place: URL { database.deletingLastPathComponent() }

    init(database: URL) {
        self.database = database
    }

    /// The oldest one first.
    var urls: [URL] { folders(Self.prefix).map(databaseURL) }
    /// Those that can still open. Nobody has tried them yet, or something stood in the way that goes away again.
    var urlsThatCanOpen: [URL] { folders(Self.prefix).filter { !isBroken($0) }.map(databaseURL) }
    /// Something can still wait in one of them. If it is settled, the person has heard that its files are lost.
    var hasUnsettledOnes: Bool { folders(Self.prefix).contains { !isSettled($0) } }
    var hasBrokenOnes: Bool { folders(Self.prefix).contains(where: isBroken) }
    /// The parts of the database are in two places. Nobody can say what is in it, and nothing may take its place.
    var isMoving: Bool { !folders(Self.movingPrefix).isEmpty }
    /// When the last one was set aside.
    var newestDate: Date? { folders(Self.prefix).last.map(date) }

    // MARK: - Set aside

    /// - returns: False if this is not possible, or if there are three already. Then the database stays where it is, and the app works from memory:
    ///   nothing is deleted, the share sheet takes no hand-in, and each start tries again. One of the three goes when its work is back, or when it
    ///   is thirty days old and settled.
    func setAside() -> Bool {
        removeOldOnes()
        guard finishMove(), folders(Self.prefix).count < Self.mostDatabases else { return false }
        var time = Int(Clock.now.timeIntervalSince1970)
        while exists(folder(Self.prefix, time)) { time += 1 }
        do {
            try FileManager.default.createDirectory(at: folder(Self.movingPrefix, time), withIntermediateDirectories: true)
        } catch {
            return false
        }
        return finishMove()
    }

    /// The parts go into a folder with another name first, and it gets its right name when it has all of them. If the app ends in the middle, the next
    /// start goes on. Call it before the database is opened.
    /// - returns: False if the parts are still in two places.
    @discardableResult
    func finishMove() -> Bool {
        for moving in folders(Self.movingPrefix) {
            do {
                // With the database in it, all is there. What stands in the old place now is a new one.
                if !exists(databaseURL(in: moving)) {
                    for part in Self.parts where exists(place.appendingPathComponent(part)) && !exists(moving.appendingPathComponent(part)) {
                        try FileManager.default.moveItem(at: place.appendingPathComponent(part), to: moving.appendingPathComponent(part))
                    }
                }
                try FileManager.default.moveItem(at: moving, to: folder(Self.prefix, time(of: moving)))
            } catch {
                return false
            }
        }
        return true
    }

    // MARK: - Take back

    /// Puts the hand-ins that wait into the database in use, with an error, so that the person sees them and can try again. Then the old database
    /// goes. If it still does not open, the person hears one time for each such database that a file was not sent.
    /// - parameters:
    ///   - hasFilesOfNobody: Asks for shared files from between two times that no other account knows, and none of these names. Nil if the app cannot
    ///     find it out. Then nobody hears a word that is perhaps wrong, and the next start asks again.
    ///   - didFindHandIn: Gets one of the hand-ins that are back.
    ///   - didLoseFile: The app cannot say for which task the file was.
    func takeBackHandIns(
        to context: NSManagedObjectContext,
        hasFilesOfNobody: (_ from: Date, _ to: Date, _ known: Set<String>) -> Bool?,
        didFindHandIn: (_ courseID: String, _ assignmentID: String) -> Void,
        didLoseFile: () -> Void
    ) {
        for folder in folders(Self.prefix) {
            guard case .handIns(let handIns) = tryToRead(folder), let known = namesOfFiles(in: context) else { continue }
            // The app can have ended after the last time, before the old database was gone.
            let missing = handIns.filter { handIn in !handIn.items.contains { known.contains(LostSharedCopies.name(of: $0.url)) } }
            guard insert(missing, to: context) else { continue }
            try? FileManager.default.removeItem(at: folder)
            if let first = missing.first { didFindHandIn(first.courseID, first.assignmentID) }
        }

        var isToBeTold = false
        var beginning = Date.distantPast
        for folder in folders(Self.prefix) {
            // A file from before this time belongs to an older database, and the person has heard of that one.
            let end = date(of: folder)
            defer { beginning = end }
            // One that perhaps opens at the next start has lost nothing yet.
            guard isBroken(folder), !isSettled(folder),
                  let known = namesOfFiles(in: context), let hasFiles = hasFilesOfNobody(beginning, end, known)
            else { continue }
            guard (try? Data().write(to: settledMark(in: folder))) != nil else { continue }
            if hasFiles { isToBeTold = true }
        }
        if isToBeTold { didLoseFile() }
        removeOldOnes()
    }

    private func removeOldOnes() {
        folders(Self.prefix)
            .filter { isSettled($0) && Clock.now.timeIntervalSince(date(of: $0)) > Self.longestTime }
            .forEach { try? FileManager.default.removeItem(at: $0) }
    }

    private func isBroken(_ folder: URL) -> Bool { exists(brokenMark(in: folder)) }

    private func brokenMark(in folder: URL) -> URL { folder.appendingPathComponent(Self.brokenMark, isDirectory: false) }

    private func isSettled(_ folder: URL) -> Bool { exists(settledMark(in: folder)) }

    private func settledMark(in folder: URL) -> URL { folder.appendingPathComponent(Self.settledMark, isDirectory: false) }

    /// A broken database can also end the app, and then the mark stays. After two such tries the app leaves it alone.
    private func tryToRead(_ folder: URL) -> Content {
        let marks = Self.tryingMarks.map { folder.appendingPathComponent($0, isDirectory: false) }
        var content = Content.broken
        if let mark = marks.first(where: { !exists($0) }) {
            guard (try? Data().write(to: mark)) != nil else { return .unknown }
            content = read(databaseURL(in: folder))
            marks.forEach { try? FileManager.default.removeItem(at: $0) }
        }
        switch content {
        case .handIns: try? FileManager.default.removeItem(at: brokenMark(in: folder))
        case .broken: try? Data().write(to: brokenMark(in: folder))
        case .unknown: break
        }
        return content
    }

    /// Also of those that have arrived.
    private func namesOfFiles(in context: NSManagedObjectContext) -> Set<String>? {
        context.performAndWait {
            let request = NSFetchRequest<FileUploadItem>(entityName: String(describing: FileUploadItem.self))
            return (try? context.fetch(request)).map { Set($0.map { LostSharedCopies.name(of: $0.localFileURL) }) }
        }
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

    private enum Content {
        /// Those that wait.
        case handIns([HandIn])
        case broken
        /// It can open later.
        case unknown
    }

    private func read(_ url: URL) -> Content {
        // A missing file would become a new and empty database.
        guard exists(url) else { return .handIns([]) }
        let container = NSPersistentContainer(name: "Database", managedObjectModel: .core)
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: url)]
        var fault: Error?
        container.loadPersistentStores { fault = $1 }
        if let fault {
            let canOpenLater = NSPersistentContainer.isBusy(fault) || NSPersistentContainer.isPhoneFull(fault) || NSPersistentContainer.isLocked(url)
            return canOpenLater ? .unknown : .broken
        }
        defer {
            let coordinator = container.persistentStoreCoordinator
            coordinator.persistentStores.forEach { try? coordinator.remove($0) }
        }

        let context = container.newBackgroundContext()
        return context.performAndWait { () -> Content in
            let request = NSFetchRequest<FileSubmission>(entityName: String(describing: FileSubmission.self))
            request.predicate = NSPredicate(
                format: "%K == NO AND %K == NO",
                #keyPath(FileSubmission.isSubmitted),
                #keyPath(FileSubmission.isHiddenOnDashboard)
            )
            guard let handIns = try? context.fetch(request) else { return .broken }
            return .handIns(handIns.map { handIn in
                HandIn(
                    courseID: handIn.courseID,
                    assignmentID: handIn.assignmentID,
                    assignmentName: handIn.assignmentName,
                    comment: handIn.comment,
                    isGroupComment: handIn.isGroupComment,
                    items: handIn.files.map { .init(url: $0.localFileURL, size: $0.fileSize, apiID: $0.apiID) }
                )
            })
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

    // MARK: - Folders

    /// The time in the name says when the database was set aside.
    private func folder(_ prefix: String, _ time: Int) -> URL {
        place.appendingPathComponent("\(prefix)\(time)", isDirectory: true)
    }

    private func time(of folder: URL) -> Int {
        folder.lastPathComponent.split(separator: "-").last.flatMap { Int($0) } ?? 0
    }

    private func date(of folder: URL) -> Date {
        Date(timeIntervalSince1970: TimeInterval(time(of: folder)))
    }

    private func folders(_ prefix: String) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: place.path)) ?? []
        return names
            .filter { $0.hasPrefix(prefix) }
            .map { place.appendingPathComponent($0, isDirectory: true) }
            .sorted { time(of: $0) < time(of: $1) }
    }

    private func databaseURL(in folder: URL) -> URL {
        folder.appendingPathComponent(UnsentWorkFolder.databaseParts[0], isDirectory: false)
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}
