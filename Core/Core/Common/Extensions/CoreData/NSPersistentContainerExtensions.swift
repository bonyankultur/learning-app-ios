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

import Combine
import CoreData
import Foundation
import SQLite3
import UIKit

extension NSManagedObjectModel {
    /// The current version of "Database.xcdatamodeld".
    ///
    /// RULE: never change a version that has been on a phone, make a new one. The app must still have the version of the saved database, or iOS cannot
    /// take the data over, and the work that waits to be sent is in it. All databases of the app have this model. `DatabaseUpdateTests` opens old ones.
    static let core: NSManagedObjectModel = {
        let modelFileURL = Bundle.core.url(forResource: "Database", withExtension: "momd")!
        return NSManagedObjectModel(contentsOf: modelFileURL)!
    }()
}

extension NSPersistentContainer {

    // MARK: - Public Static Interface

    public static let shared = create(appGroup: Bundle.main.appGroupID())

    public static func create(appGroup: String? = Bundle.main.appGroupID(),
                              session: LoginSession? = nil)
    -> NSPersistentContainer {
        create(appGroup: appGroup, session: session, unsentWork: .shared)
    }

    /// - parameters:
    ///   - unsentWork: A test has a folder of its own.
    ///   - isExtension: True in the widget and in the share sheet. They move no database, because the app can have it open.
    static func create(
        appGroup: String?,
        session: LoginSession?,
        unsentWork: UnsentWorkFolder,
        isExtension: Bool = Bundle.isExtension
    ) -> NSPersistentContainer {
        registerCoreTransformers()
        let container = NSPersistentContainer(name: "Database", managedObjectModel: .core)

        // The database of all accounts knows the work that waits to be sent.
        let movedDatabase = session == nil ? unsentWork.prepareDatabase() : nil
        let dbUrl = movedDatabase ?? {
            let url = URL.Directories.databaseURL(appGroup: appGroup, session: session)
            let parentDirectory = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parentDirectory, withIntermediateDirectories: true, attributes: nil)
            if let session {
                // With an app group, the database is in the shared folder, and the offline files are in the app's own.
                AccountBackup.keepOut(parentDirectory.deletingLastPathComponent())
                AccountBackup.keepOut(URL.Directories.documents.appendingPathComponent(session.uniqueID, isDirectory: true))
            }
            return  url
        }()

        // The answer for an upload can open the account on another thread in the same moment. Then both would bring back the same hand-ins.
        let lock = session == nil ? nil : openingLock(for: dbUrl)
        lock?.lock()
        defer { lock?.unlock() }

        let aside = session == nil ? nil : AsideAccountDatabase(database: dbUrl)
        let end = ProcessInfo.processInfo.systemUptime + longestWait
        // As long as a part of the database is in another place, a new one would take the rest of it.
        let isWhole = isExtension ? aside?.isMoving != true : aside?.finishMove() != false
        guard isWhole, waitUntilFree(dbUrl, until: end) else {
            createInMemoryStore(in: container)
            return container
        }

        container.persistentStoreDescriptions = [
            NSPersistentStoreDescription(url: dbUrl)
        ]

        container.loadPersistentStores { _, error in
            guard error == nil else {
                if isLocked(dbUrl) { return createInMemoryStoreUntilUnlock(in: container, instead: dbUrl) }
                return openAgainOrSetAside(dbUrl, in: container, until: end) {
                    if isExtension { return false }
                    return aside?.setAside() ?? unsentWork.setAsideDatabase(at: dbUrl)
                }
            }
            container.setUp()
        }

        // Not for a database in the memory: it knows no file, and then all of them would look lost.
        if dbUrl == unsentWork.database, container.persistentStoreCoordinator.persistentStore(for: dbUrl) != nil {
            let context = container.newBackgroundContext()
            unsentWork.moveOldUploads(in: context)
            unsentWork.restoreLostRecords(in: context)
            unsentWork.takeBackWork(in: context)
            unsentWork.removeLostFiles(in: context)
            unsentWork.markInterruptedWork(in: context)
        }
        if let session, let aside, !isExtension, !aside.urls.isEmpty, container.persistentStoreCoordinator.persistentStore(for: dbUrl) != nil {
            aside.takeBackHandIns(
                to: container.newBackgroundContext(),
                hasFilesOfNobody: { beginning, end, known in
                    LostSharedCopies().foldersOfNobody(besides: session, after: beginning, until: end, known: known).map { !$0.isEmpty }
                },
                didFindHandIn: { LocalNotificationsInteractor().sendFailedNotification(courseID: $0, assignmentID: $1, of: session) },
                didLoseFile: { LocalNotificationsInteractor().sendFailedNotification() }
            )
        }
        return container
    }

    public static func registerCoreTransformers() {
        FileUploadTargetTransformer.register()
        UIColorTransformer.register()
        DiscussionCheckpointStepTransformer.register()
        StringSetValueTransformer.register()
    }

    // MARK: - Public Instance Methods

    public func clearAllRecords() throws {
        try persistentStoreCoordinator.managedObjectModel.entities.forEach { (entity) in
            if let name = entity.name {
                let fetch = NSFetchRequest<NSFetchRequestResult>(entityName: name)
                let request = NSBatchDeleteRequest(fetchRequest: fetch)
                try viewContext.execute(request)
            }
        }
        try viewContext.save()
    }

    public func destroy() {
        do {
            for description in persistentStoreDescriptions {
                if let url = description.url {
                    try persistentStoreCoordinator.destroyPersistentStore(at: url,
                                                                          ofType: description.type,
                                                                          options: nil)
                }
            }
        } catch {
            // It's not the worst thing ever if we can't destroy the db
            // because it is scoped to the user
            print(error)
        }
    }

    @objc open func performWriteTask(_ block: @escaping (NSManagedObjectContext) -> Void) {
        let context = writeContext ?? {
            let context = newBackgroundContext()
            context.automaticallyMergesChangesFromParent = true
            context.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
            writeContext = context
            return context
        }()
        context.perform { block(context) }
    }

    public var backgroundReadContext: NSManagedObjectContext {
        cachedBackgroundReadContext ?? {
            let context = newBackgroundContext()
            context.automaticallyMergesChangesFromParent = true
            context.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
            cachedBackgroundReadContext = context
            return context
        }()
    }

    // MARK: - Private Methods

    /// Between a restart of the phone and its first unlock, nobody can read the files of the app. The system can start the app or a
    /// widget then. The database is not broken, so it must not be destroyed.
    static func isLocked(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path) && (try? FileHandle(forReadingFrom: url)) == nil
    }

    private static func createInMemoryStoreUntilUnlock(in container: NSPersistentContainer, instead url: URL) {
        createInMemoryStore(in: container)
        // What is written into the memory is lost later. So the next start, with the real database, must come before anybody works here.
        // An app that the system has paused can miss the first message, and then the second one comes when a person opens it.
        unlockSubscription = Publishers
            .Merge(
                NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification),
                NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            )
            .first { _ in !isLocked(url) }
            .sink { _ in exit(EXIT_SUCCESS) }
    }

    /// Work that waits to be sent is in each database, so none is destroyed at a start.
    /// - parameters:
    ///   - end: See `longestWait`.
    ///   - setAside: Gives the file another name. Then a new database can take its place.
    private static func openAgainOrSetAside(_ url: URL, in container: NSPersistentContainer, until end: TimeInterval, setAside: @escaping () -> Bool) {
        let timeLeft = end - ProcessInfo.processInfo.systemUptime
        if timeLeft > 0, FileManager.default.fileExists(atPath: url.path) { Thread.sleep(forTimeInterval: min(0.5, timeLeft)) }
        guard waitUntilFree(url, until: end) else { return createInMemoryStore(in: container) }
        container.loadPersistentStores { _, error in
            guard let error else { return container.setUp() }
            if isBusy(error), ProcessInfo.processInfo.systemUptime < end { return openAgainOrSetAside(url, in: container, until: end, setAside: setAside) }
            // The database is not broken then, and a new one would not fit either. The next start tries again.
            if isPhoneFull(error) || isBusy(error) { return createInMemoryStore(in: container) }
            guard setAside() else { return createInMemoryStore(in: container) }

            container.loadPersistentStores { _, error in
                guard error == nil else { return createInMemoryStore(in: container) }
                container.setUp()
            }
        }
    }

    /// One for each account, so that nobody waits for the database of somebody else.
    private static func openingLock(for url: URL) -> NSLock {
        openingLocksLock.withLock {
            if let lock = openingLocks[url.path] { return lock }
            let lock = NSLock()
            openingLocks[url.path] = lock
            return lock
        }
    }

    /// For all tries together. The app shows nothing in this time, and iOS ends one that needs too long for its start.
    static let longestWait: TimeInterval = 3

    /// Another part of the app can have the database for itself, for example to take it over after an update. Core Data itself waits for minutes then,
    /// so the app asks SQLite first. This changes nothing in the database.
    /// - returns: False if it is still not free. A database with another fault counts as free, because Core Data finds that out.
    static func waitUntilFree(_ url: URL, until end: TimeInterval) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return true }
        sqlite3_busy_timeout(database, Int32(max(0, end - ProcessInfo.processInfo.systemUptime) * 1000))
        let code = sqlite3_exec(database, "BEGIN IMMEDIATE; ROLLBACK", nil, nil, nil) & 0xff
        return code != SQLITE_BUSY && code != SQLITE_LOCKED
    }

    static func isPhoneFull(_ error: Error) -> Bool {
        let sqliteFull = 13
        return isAny(error) { error in
            error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError
                || error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC)
                || sqliteCode(of: error) == sqliteFull
        }
    }

    /// Another part of the app works with the database in this moment.
    static func isBusy(_ error: Error) -> Bool {
        let sqliteBusy = 5
        let sqliteLocked = 6
        return isAny(error) { [sqliteBusy, sqliteLocked].contains(sqliteCode(of: $0)) }
    }

    /// Core Data gives the error of the file system or the one of SQLite, and both can be inside another error.
    private static func isAny(_ error: Error, _ isWanted: (NSError) -> Bool) -> Bool {
        let error = error as NSError
        if isWanted(error) { return true }
        return (error.userInfo[NSUnderlyingErrorKey] as? Error).map { isAny($0, isWanted) } ?? false
    }

    private static func sqliteCode(of error: NSError) -> Int? {
        let code = error.domain == NSSQLiteErrorDomain ? error.code : (error.userInfo[NSSQLiteErrorDomain] as? NSNumber)?.intValue
        // The upper part of the number only says more about the same fault.
        return code.map { $0 & 0xff }
    }

    /// True if the real database could not be opened. What is written here is lost with the end of the app.
    public var isOnlyInMemory: Bool { objc_getAssociatedObject(self, &onlyInMemoryKey) as? Bool ?? false }

    private static func createInMemoryStore(in container: NSPersistentContainer) {
        objc_setAssociatedObject(container, &onlyInMemoryKey, true, .OBJC_ASSOCIATION_RETAIN)
        container.persistentStoreDescriptions = [
            NSPersistentStoreDescription(url: URL(fileURLWithPath: "/dev/null"))
        ]
        container.loadPersistentStores { _, error in
            if let error = error {
                fatalError(error.localizedDescription)
            }
            container.setUp()
        }
    }

    private func setUp() {
        viewContext.automaticallyMergesChangesFromParent = true
        viewContext.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
    }

    private var writeContext: NSManagedObjectContext? {
        get { objc_getAssociatedObject(self, &writeContextKey) as? NSManagedObjectContext }
        set { objc_setAssociatedObject(self, &writeContextKey, newValue, .OBJC_ASSOCIATION_RETAIN) }
    }

    private var cachedBackgroundReadContext: NSManagedObjectContext? {
        get { objc_getAssociatedObject(self, &backgroundReadContextKey) as? NSManagedObjectContext }
        set { objc_setAssociatedObject(self, &backgroundReadContextKey, newValue, .OBJC_ASSOCIATION_RETAIN) }
    }
}

private var unlockSubscription: AnyCancellable?
private let openingLocksLock = NSLock()
private var openingLocks: [String: NSLock] = [:]
private var writeContextKey: UInt8 = 0
private var onlyInMemoryKey: UInt8 = 0
private var backgroundReadContextKey: UInt8 = 0
