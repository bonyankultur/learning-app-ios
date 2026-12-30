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

/// The share page copies each file into the folder of the app group, and a hand-in needs its copy until it has arrived. If nobody hands the
/// files in, or if the account has left the phone since, nothing else deletes the copies.
public struct LostSharedCopies {
    private static let folderName = "share-submit"
    /// The share page can still be open with files that no database knows yet.
    private static let minimumAge: TimeInterval = 24 * 60 * 60

    /// It has one folder for each file.
    static var root: URL? {
        Bundle.main.appGroupID()
            .flatMap { URL.Directories.sharedContainer(appGroup: $0) }?
            .appendingPathComponent(folderName, isDirectory: true)
    }

    private let root: URL?
    private let savedSessions: () -> Set<LoginSession>?
    private let databaseURL: (LoginSession) -> URL
    private let queue: DispatchQueue

    public init() {
        self.init(
            root: Self.root,
            savedSessions: { LoginSession.savedSessions() },
            databaseURL: { URL.Directories.databaseURL(appGroup: Bundle.main.appGroupID(), session: $0) }
        )
    }

    /// - parameters:
    ///   - savedSessions: Nil if nobody can read them. Then nothing is deleted.
    init(
        root: URL?,
        savedSessions: @escaping () -> Set<LoginSession>?,
        databaseURL: @escaping (LoginSession) -> URL,
        queue: DispatchQueue = DispatchQueue(label: "com.instructure.icanvas.lost-shared-copies", qos: .utility)
    ) {
        self.root = root
        self.savedSessions = savedSessions
        self.databaseURL = databaseURL
        self.queue = queue
    }

    /// Call it at the start, before an account opens. Then no other part of the app has a database of an account open at the same time. Only
    /// the deletion is done in the background.
    public func delete() {
        guard let root else { return }
        let folders = Dictionary(grouping: oldFolders(in: root), by: hasFiles)
        // A finished hand-in deletes only the file. Its database still knows the address, but nobody needs an empty folder.
        var lostFolders = folders[false] ?? []
        // Most starts have no old file and open no database.
        if let folders = folders[true], let sessions = savedSessions(), let names = namesInUse(by: sessions) {
            lostFolders += folders.filter { !names.contains($0.lastPathComponent) }
        }
        guard !lostFolders.isEmpty else { return }
        queue.async { [lostFolders] in lostFolders.forEach { try? FileManager.default.removeItem(at: $0) } }
    }

    // MARK: - Files of a database that does not open

    /// The folder of a copy. The first part of the path can be another one after an update of the app.
    static func name(of url: URL) -> String {
        url.pathComponents.drop { $0 != folderName }.dropFirst().first ?? url.path
    }

    /// - returns: Nil if the copy is gone.
    static func shareDate(of url: URL) -> Date? {
        let folder = root?.appendingPathComponent(name(of: url), isDirectory: true)
        return (try? folder?.resourceValues(forKeys: [.creationDateKey]))?.creationDate
    }

    /// - parameters:
    ///   - session: The account whose database does not open. All its other files are in `known`.
    ///   - beginning: The time when the person shared the file must be after this one.
    ///   - known: See `name(of:)`.
    ///   - countsBroken: True if the files are to be deleted. A broken database of another account can know one of them, so the answer is nil as long as
    ///     there is one. With false, two accounts with such a database would wait for each other for ever if it counted.
    /// - returns: The files that no other account knows. Nil if the app cannot find it out.
    func foldersOfNobody(
        besides session: LoginSession,
        after beginning: Date,
        until end: Date,
        known: Set<String>,
        countsBroken: Bool = false
    ) -> [URL]? {
        guard let root else { return [] }
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? []
        let candidates = folders.filter { folder in
            guard !known.contains(folder.lastPathComponent),
                  let date = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate
            else { return false }
            return date > beginning && date <= end && hasFiles(folder)
        }
        guard !candidates.isEmpty else { return [] }
        guard let sessions = savedSessions(), let names = namesInUse(by: sessions, besides: session, countsBroken: countsBroken) else { return nil }
        return candidates.filter { !names.contains($0.lastPathComponent) }
    }

    /// At the logout. The databases that do not open go with the person, and so must the files that only they know. If another database cannot be read
    /// now, `delete` does it at a later start.
    /// - parameters:
    ///   - isOnlyInMemory: The database in use does not open now either. Then all files up to now can be of this person.
    func deleteFilesOfUnreadDatabases(of session: LoginSession, isOnlyInMemory: Bool) {
        let aside = AsideAccountDatabase(database: databaseURL(session))
        guard let end = isOnlyInMemory || aside.isMoving ? Clock.now : aside.newestDate else { return }
        foldersOfNobody(besides: session, after: .distantPast, until: end, known: [], countsBroken: true)?
            .forEach { try? FileManager.default.removeItem(at: $0) }
    }

    // MARK: - Private helpers

    /// A copied file has the date of its original, so only the date of the folder tells when the person shared it.
    private func oldFolders(in root: URL) -> [URL] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return folders.filter { folder in
            guard let date = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate else { return false }
            return Clock.now.timeIntervalSince(date) > Self.minimumAge
        }
    }

    /// - returns: True also if the folder can not be read.
    private func hasFiles(_ folder: URL) -> Bool {
        var isReadable = true
        let content = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) { _, _ in
            isReadable = false
            return false
        }
        guard let content else { return true }
        for case let url as URL in content where (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true {
            return true
        }
        return !isReadable
    }

    /// - returns: Nil if one of the databases does not answer. It can know any of the copies.
    private func namesInUse(by sessions: Set<LoginSession>, besides leftOut: LoginSession? = nil, countsBroken: Bool = true) -> Set<String>? {
        var names: Set<String> = []
        // The view of a child brings its parent along, so the one that is left out is found by its database.
        let leftOutURL = leftOut.map(databaseURL)
        for url in LostOfflineFolders.withParents(sessions).map(databaseURL) where url != leftOutURL {
            let aside = AsideAccountDatabase(database: url)
            // The one that did not open can know a copy too. While it stays, its copies stay.
            guard !aside.isMoving, !(countsBroken && aside.hasBrokenOnes) else { return nil }
            let inUse = FileManager.default.fileExists(atPath: url.path) ? url : nil
            for url in [inUse].compactMap({ $0 }) + aside.urlsThatCanOpen {
                guard let urls = sharedURLs(inDatabaseAt: url) else { return nil }
                names.formUnion(urls.map(Self.name))
            }
        }
        return names
    }

    /// The usual way to open the database of an account makes a new one if the old one does not open. This one changes nothing. After an
    /// update with another model it does not open the old databases, so nothing is deleted until each account has been open once.
    private func sharedURLs(inDatabaseAt url: URL) -> [URL]? {
        NSPersistentContainer.registerCoreTransformers()
        let container = NSPersistentContainer(name: "Database", managedObjectModel: .core)
        let description = NSPersistentStoreDescription(url: url)
        description.shouldMigrateStoreAutomatically = false
        // The app is starting and shows nothing yet.
        description.timeout = NSPersistentContainer.longestWait
        container.persistentStoreDescriptions = [description]
        var isOpen = false
        container.loadPersistentStores { _, error in isOpen = error == nil }
        guard isOpen else { return nil }
        defer {
            let coordinator = container.persistentStoreCoordinator
            coordinator.persistentStores.forEach { try? coordinator.remove($0) }
        }

        let context = container.newBackgroundContext()
        return context.performAndWait { () -> [URL]? in
            let request = NSFetchRequest<FileUploadItem>(entityName: String(describing: FileUploadItem.self))
            return try? context.fetch(request).map(\.localFileURL)
        }
    }
}
