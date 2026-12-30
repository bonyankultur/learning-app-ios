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
    static func create(appGroup: String?, session: LoginSession?, unsentWork: UnsentWorkFolder) -> NSPersistentContainer {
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

        container.persistentStoreDescriptions = [
            NSPersistentStoreDescription(url: dbUrl)
        ]

        container.loadPersistentStores { _, error in
            guard error == nil else {
                if isLocked(dbUrl) { return createInMemoryStoreUntilUnlock(in: container, instead: dbUrl) }
                return openAgainOrSetAside(dbUrl, in: container) {
                    session == nil ? unsentWork.setAsideDatabase(at: dbUrl) : AsideAccountDatabase(database: dbUrl).setAside()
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
        if let session, container.persistentStoreCoordinator.persistentStore(for: dbUrl) != nil {
            takeBackHandIns(of: session, from: AsideAccountDatabase(database: dbUrl), to: container)
        }
        return container
    }

    private static func takeBackHandIns(of session: LoginSession, from aside: AsideAccountDatabase, to container: NSPersistentContainer) {
        // The share page can be open at the same time, and then both would take them.
        guard aside.url != nil, !Bundle.isExtension else { return }
        aside.takeBackHandIns(
            to: container.newBackgroundContext(),
            hasFilesOfNobody: { LostSharedCopies().hasFilesOfNobody(besides: session) },
            didFindHandIn: { LocalNotificationsInteractor().sendFailedNotification(courseID: $0, assignmentID: $1, of: session) },
            didLoseFile: { LocalNotificationsInteractor().sendFailedNotification() }
        )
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
    ///   - setAside: Gives the file another name. Then a new database can take its place.
    private static func openAgainOrSetAside(_ url: URL, in container: NSPersistentContainer, setAside: @escaping () -> Bool) {
        // At the first start after an update, another part of the app can be taking the database over in this moment.
        if FileManager.default.fileExists(atPath: url.path) { Thread.sleep(forTimeInterval: 0.5) }
        container.loadPersistentStores { _, error in
            guard let error else { return container.setUp() }
            // The database is not broken then, and a new one would not fit either. The next start tries again.
            if isPhoneFull(error) { return createInMemoryStore(in: container) }
            guard setAside() else { return createInMemoryStore(in: container) }

            container.loadPersistentStores { _, error in
                guard error == nil else { return createInMemoryStore(in: container) }
                container.setUp()
            }
        }
    }

    /// Core Data gives the error of the file system or the one of SQLite, and both can be inside another error.
    static func isPhoneFull(_ error: Error) -> Bool {
        let error = error as NSError
        let sqliteFull = 13
        if error.domain == NSCocoaErrorDomain, error.code == NSFileWriteOutOfSpaceError { return true }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return true }
        if error.domain == NSSQLiteErrorDomain, error.code == sqliteFull { return true }
        if (error.userInfo[NSSQLiteErrorDomain] as? NSNumber)?.intValue == sqliteFull { return true }
        return (error.userInfo[NSUnderlyingErrorKey] as? Error).map(isPhoneFull) ?? false
    }

    private static func createInMemoryStore(in container: NSPersistentContainer) {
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
private var writeContextKey: UInt8 = 0
private var backgroundReadContextKey: UInt8 = 0
