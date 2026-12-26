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

/// The place of the work that a person has not sent yet: the copies of the files, and the database that knows whose they are.
///
/// It is not in the caches and not in the temporary folder, because the system empties those when the phone is full. It is not in the
/// backup: a film can be very large, the work of a pupil has no place in the cloud of the family, and the old places were not in the
/// backup either. The files can be read after the first unlock and not before, as a background upload goes on while the phone is locked.
struct UnsentWorkFolder {
    static let shared = UnsentWorkFolder(
        root: URL.Directories.applicationSupport.appendingPathComponent("UnsentWork", isDirectory: true),
        oldDatabaseFolder: URL.Directories.caches,
        oldUploads: URL.Directories.temporary.appendingPathComponent("uploads", isDirectory: true)
    )

    private static let scheme = "unsent-work"
    /// All that belongs to the database. The last one holds its larger pictures.
    static let databaseParts = ["Database.sqlite", "Database.sqlite-wal", "Database.sqlite-shm", ".Database_SUPPORT"]

    let root: URL
    let oldDatabaseFolder: URL
    let oldUploads: URL

    var uploads: URL { root.appendingPathComponent("uploads", isDirectory: true) }
    var database: URL { databaseFolder.appendingPathComponent(Self.databaseParts[0], isDirectory: false) }
    private var databaseFolder: URL { root.appendingPathComponent("Database", isDirectory: true) }

    /// True between a restart of the phone and its first unlock. Nothing here can be read then, and nothing must be deleted.
    var isLocked: Bool {
        [database, oldDatabaseFolder.appendingPathComponent(Self.databaseParts[0])].contains(where: NSPersistentContainer.isLocked)
    }

    /// A folder for another kind of unsent things, with a part of its own for each account.
    /// - parameters:
    ///   - name: Not "uploads", "records" or "Database". The app takes files out of those by its own rules.
    func folder(named name: String, of session: LoginSession) throws -> URL {
        try createRoot()
        let folder = root
            .appendingPathComponent(name, isDirectory: true)
            .appendingPathComponent(session.uniqueID, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: - Move from the old places

    /// Moves the database here, one time, before it is opened.
    ///
    /// The parts go into a folder with another name first, and this folder gets its right name when it has all of them. So an app that
    /// ends in the middle goes on at the next start. The parts are never copied, so a full phone is no problem.
    /// - returns: The old place if the move is not possible. The next start tries again.
    func prepareDatabase() -> URL {
        let movingFolder = root.appendingPathComponent("Database.moving", isDirectory: true)
        if exists(databaseFolder) { return database }

        do {
            try createRoot()
            try FileManager.default.createDirectory(at: movingFolder, withIntermediateDirectories: true)
            for part in Self.databaseParts {
                try moveIfNeeded(oldDatabaseFolder.appendingPathComponent(part), to: movingFolder.appendingPathComponent(part))
            }
            try FileManager.default.moveItem(at: movingFolder, to: databaseFolder)
            return database
        } catch {
            for part in Self.databaseParts {
                try? moveIfNeeded(movingFolder.appendingPathComponent(part), to: oldDatabaseFolder.appendingPathComponent(part))
            }
            return oldDatabaseFolder.appendingPathComponent(Self.databaseParts[0], isDirectory: false)
        }
    }

    private static let asidePrefix = "Database.aside-"
    private static let tryingMarks = ["trying", "trying again"]
    private static let logoutPrefix = "logout-"

    /// If the app ended before an upload had started, or while the server got the hand-in, nothing tells the person. With an error, the page
    /// of the task shows the work and the button to try again. If the server has the work, the page of the task finds that out.
    func markInterruptedWork(in context: NSManagedObjectContext) {
        context.performAndWait {
            let files: [File] = context.fetch(NSPredicate(
                format: "%K != nil AND %K == nil AND ((%K == nil AND %K == nil) OR %K == %@)",
                #keyPath(File.contextRaw),
                #keyPath(File.uploadError),
                #keyPath(File.taskID),
                #keyPath(File.id),
                #keyPath(File.taskID), UploadManager.handInTaskID
            ))
            let interrupted = files.filter { $0.batchID != nil && $0.isFoundAgain } + commentsWithoutAnswer(in: context)
            let runningComments = commentsInUpload(in: context)
            for file in interrupted where !(file.isPartOfComment && file.batchID.map(runningComments.contains) == true) {
                file.uploadError = String(localized: "There was an unexpected error. Please try again.", bundle: .core)
                file.taskID = nil
            }
            if context.hasChanges { try? context.save() }
        }
    }

    /// The system still uploads one of their files. When it ends, the upload manager marks all files together. Until then the comment is on its
    /// way, and a button to try again would send its files a second time.
    private func commentsInUpload(in context: NSManagedObjectContext) -> Set<String> {
        let files: [File] = context.fetch(NSPredicate(format: "%K != nil AND %K != nil", #keyPath(File.batchID), #keyPath(File.taskID)))
        return Set(files.filter { $0.isPartOfComment }.compactMap { $0.batchID })
    }

    /// The server has the files of these comments, but perhaps not the comments. A comment that has arrived leaves no file here. Only the
    /// files of older versions stayed, and those have no record beside them.
    private func commentsWithoutAnswer(in context: NSManagedObjectContext) -> [File] {
        let files: [File] = context.fetch(NSPredicate(
            format: "%K != nil AND %K == nil AND %K == nil AND %K != nil",
            #keyPath(File.batchID),
            #keyPath(File.uploadError),
            #keyPath(File.taskID),
            #keyPath(File.id)
        ))
        return files.filter { $0.isPartOfComment && hasRecord(of: $0) }
    }

    /// Gives a database that does not open another name. Nothing of it is deleted.
    /// - returns: False if this is not possible.
    func setAsideDatabase(at url: URL) -> Bool {
        let folder = url.deletingLastPathComponent()
        let asideFolder = root.appendingPathComponent(Self.asidePrefix + UUID.string, isDirectory: true)
        do {
            try createRoot()
            try FileManager.default.createDirectory(at: asideFolder, withIntermediateDirectories: true)
            for part in Self.databaseParts {
                try moveIfNeeded(folder.appendingPathComponent(part), to: asideFolder.appendingPathComponent(part))
            }
            return true
        } catch {
            for part in Self.databaseParts {
                try? moveIfNeeded(asideFolder.appendingPathComponent(part), to: folder.appendingPathComponent(part))
            }
            return false
        }
    }

    /// While there is one, a file without a record can belong to it. After thirty days it goes.
    private func hasDatabaseAside() -> Bool {
        let folders = asideFolders()
        let oldFolders = folders.filter(isOld)
        oldFolders.forEach { try? FileManager.default.removeItem(at: $0) }
        return folders.count > oldFolders.count
    }

    private func asideFolders() -> [URL] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.filter { $0.lastPathComponent.hasPrefix(Self.asidePrefix) }
    }

    /// Tries each database again that did not open, for example because the phone was full. Its waiting work goes into the database that is
    /// in use now, and only then the old one is deleted.
    func takeBackWork(in context: NSManagedObjectContext) {
        let folders = asideFolders()
        guard !folders.isEmpty else { return }
        let accounts = LoginSession.sessions
        for folder in folders {
            // Only the old database knows whose files these are. The system can empty their old place before it opens.
            moveAllOldUploads()
            // Without an account, nobody could get the work now.
            guard !accounts.isEmpty else { continue }

            // A broken database can also end the app, and then the mark stays. After two such tries the app leaves this database alone. Else
            // it would never open again. One is not enough, because the system or the person can also end the app at this moment.
            let marks = Self.tryingMarks.map { folder.appendingPathComponent($0, isDirectory: false) }
            guard let mark = marks.first(where: { !exists($0) }), (try? Data().write(to: mark)) != nil else { continue }
            let isDone = takeBackWork(of: accounts, fromDatabaseIn: folder, to: context)
            (isDone ? [folder] : marks).forEach { try? FileManager.default.removeItem(at: $0) }
        }
    }

    private func takeBackWork(of accounts: Set<LoginSession>, fromDatabaseIn folder: URL, to context: NSManagedObjectContext) -> Bool {
        guard let container = openDatabase(in: folder) else { return false }
        defer {
            let coordinator = container.persistentStoreCoordinator
            coordinator.persistentStores.forEach { try? coordinator.remove($0) }
        }
        let loggedOut = loggedOutUsers(in: folder)
        let hasLoggedOut = { (user: File.User) -> Bool in loggedOut.contains { user.belongs(to: $0) } }
        let isWanted = { (user: File.User) -> Bool in
            accounts.contains { user.belongs(to: $0) } && !hasLoggedOut(user)
        }
        return takeBackWork(where: isWanted, deleteWhere: hasLoggedOut, from: container.newBackgroundContext(), to: context)
    }

    /// A database that does not open keeps the work of an account that logs out. With this, the work does not come back at a new login.
    func rememberLogout(of session: LoginSession) {
        for folder in asideFolders() {
            let url = folder.appendingPathComponent(Self.logoutPrefix + UUID.string, isDirectory: false)
            try? File.User(session: session).savedForm?.write(to: url, options: .atomic)
        }
    }

    private func loggedOutUsers(in folder: URL) -> [File.User] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.lastPathComponent.hasPrefix(Self.logoutPrefix) }
            .compactMap { try? JSONDecoder().decode(File.User.self, from: Data(contentsOf: $0)) }
    }

    private func openDatabase(in folder: URL) -> NSPersistentContainer? {
        let url = folder.appendingPathComponent(Self.databaseParts[0], isDirectory: false)
        // A missing file would become a new and empty database.
        guard exists(url) else { return nil }
        let container = NSPersistentContainer(name: "Database", managedObjectModel: .core)
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: url)]
        var isOpen = false
        container.loadPersistentStores { _, error in isOpen = error == nil }
        return isOpen ? container : nil
    }

    /// - parameters:
    ///   - isWanted: False for a person who has logged out since. A logout deletes the unsent work, so it must not come back.
    ///   - hasLoggedOut: Only the files of these are deleted. An account can also be missing without a logout.
    /// - returns: False if one of the two databases did not answer, or if a file could not move. The old database must stay then.
    private func takeBackWork(
        where isWanted: (File.User) -> Bool,
        deleteWhere hasLoggedOut: (File.User) -> Bool,
        from oldContext: NSManagedObjectContext,
        to context: NSManagedObjectContext
    ) -> Bool {
        let request = NSFetchRequest<File>(entityName: String(describing: File.self))
        request.predicate = NSPredicate(format: "%K != nil AND %K != nil", #keyPath(File.batchID), #keyPath(File.localFileURL))

        var urlsAfterLogout: [URL] = []
        let waiting = oldContext.performAndWait { () -> [(record: UnsentFileRecord, url: URL)]? in
            guard let files = try? oldContext.fetch(request) else { return nil }
            urlsAfterLogout = files.filter { file in file.user.map(hasLoggedOut) == true }.compactMap { $0.localFileURL }
            return files.compactMap { file -> (record: UnsentFileRecord, url: URL)? in
                guard let user = file.user, isWanted(user),
                      let url = file.localFileURL,
                      let record = UnsentFileRecord(file: file, path: url.lastPathComponent)
                else { return nil }
                return (record, url)
            }
        }
        guard let waiting else { return false }

        return context.performAndWait { () -> Bool in
            guard let files = try? context.fetch(request) else { return false }
            let known = Set(files.compactMap { $0.localFileURL.map(folderAndName) })
            var isComplete = true
            var recordsWithoutCopy: [(record: UnsentFileRecord, url: URL)] = []
            for (record, oldURL) in waiting where !known.contains(folderAndName(of: oldURL)) {
                let path = folderAndName(of: oldURL).joined(separator: "/")
                if let url = [moveOldUpload(oldURL), oldURL].compactMap({ $0 }).first(where: exists) {
                    record.write(to: context.insert(), url: url)
                } else if exists(oldUploads.appendingPathComponent(path, isDirectory: false)) {
                    isComplete = false
                } else if record.fileID != nil, record.uploadError != nil {
                    // The server has the file, but not the comment that it belongs to. The copy goes after the upload.
                    recordsWithoutCopy.append((record, uploads.appendingPathComponent(path, isDirectory: false)))
                }
                // All others have arrived, or the person has deleted them.
            }
            // Without a copy, nothing tells later that the comment has arrived since. So they come back only in the last pass.
            if isComplete {
                recordsWithoutCopy.forEach { $0.record.write(to: context.insert(), url: $0.url) }
            }
            if context.hasChanges, (try? context.save()) == nil {
                context.rollback()
                return false
            }
            // The logout has told the person that this is deleted. Only the old database knows whose files these are.
            for url in urlsAfterLogout where !known.contains(folderAndName(of: url)) {
                try? remove(moveOldUpload(url) ?? url)
            }
            return isComplete
        }
    }

    /// The first part of the path is another one in the old place.
    private func folderAndName(of url: URL) -> [String] {
        Array(url.pathComponents.suffix(2))
    }

    private func moveAllOldUploads() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: oldUploads, includingPropertiesForKeys: nil)) ?? []
        guard !folders.isEmpty else { return }
        try? FileManager.default.createDirectory(at: uploads, withIntermediateDirectories: true)
        for folder in folders {
            try? moveIfNeeded(folder, to: uploads.appendingPathComponent(folder.lastPathComponent, isDirectory: true))
        }
    }

    /// Moves the files that already wait. Each one goes in one step, and then its record. If the app ends between the two, the next
    /// start finds the file here and only changes the record.
    func moveOldUploads(in context: NSManagedObjectContext) {
        context.performAndWait {
            // A comment whose file has arrived has no address any more, but it still belongs to a person.
            let files: [File] = context.fetch(NSPredicate(
                format: "%K != nil OR %K != nil",
                #keyPath(File.localFileURL),
                #keyPath(File.batchID)
            ))
            for file in files {
                // Older versions saved the person in another order, and the database compares it now.
                if let user = file.user, user.savedForm != file.userRaw { file.user = user }
                guard let url = file.localFileURL, let newURL = moveOldUpload(url) else { continue }
                file.localFileURL = newURL
            }
            if context.hasChanges { try? context.save() }
        }
    }

    /// - returns: Nil if the file is none of the old uploads, or if it is gone.
    private func moveOldUpload(_ url: URL) -> URL? {
        // The first part of an old path is another one after an update of the app.
        let oldFolder = "/" + oldUploads.pathComponents.suffix(2).joined(separator: "/") + "/"
        guard url.isFileURL, let range = url.path.range(of: oldFolder, options: .backwards) else { return nil }
        let name = String(url.path[range.upperBound...])
        let newURL = uploads.appendingPathComponent(name, isDirectory: false)
        if exists(newURL) { return newURL }

        guard let oldURL = [url, oldUploads.appendingPathComponent(name, isDirectory: false)].first(where: exists) else { return nil }
        do {
            try createRoot()
            try FileManager.default.createDirectory(at: newURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: oldURL, to: newURL)
            return newURL
        } catch {
            return nil
        }
    }

    private func moveIfNeeded(_ url: URL, to newURL: URL) throws {
        guard exists(url), !exists(newURL) else { return }
        try FileManager.default.moveItem(at: url, to: newURL)
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: - Files

    /// - returns: The copy, in a folder of its own.
    func add(_ url: URL) throws -> URL {
        try createRoot()
        let copy = uploads
            .appendingPathComponent(UUID.string, isDirectory: true)
            .appendingPathComponent(url.lastPathComponent, isDirectory: false)
        do {
            try url.copy(to: copy)
            return copy
        } catch {
            // A full phone can leave a part of the file.
            try? remove(copy)
            throw error
        }
    }

    func remove(_ url: URL) throws {
        // Each file has a folder of its own here. A shorter path would lead to the folder of all.
        let hasOwnFolder = path(of: url)?.split(separator: "/").count == 2
        try FileManager.default.removeItem(at: hasOwnFolder ? url.deletingLastPathComponent() : url)
    }

    /// Takes away what nobody can send any more. The system does not empty this folder, so the app must.
    ///
    /// A hand-in and a comment are found again by the page of the task. The pages for a message, for a list of files and for a text with
    /// pictures give their uploads a new name each time, so after a new start nobody finds those.
    func removeLostFiles(in context: NSManagedObjectContext) {
        guard !hasDatabaseAside() else { return }
        context.performAndWait {
            let request = NSFetchRequest<File>(entityName: String(describing: File.self))
            request.predicate = NSPredicate(format: "%K != nil", #keyPath(File.batchID))
            // Without an answer of the database, all files look lost.
            guard let files = try? context.fetch(request) else { return }

            for file in files where !file.isUploading && !file.isFoundAgain {
                if let url = file.localFileURL { try? remove(url) }
                context.delete(file)
            }
            if context.hasChanges, (try? context.save()) == nil { return }

            let known = Set(files.filter { !$0.isDeleted }.compactMap { file in file.localFileURL.flatMap(folderName) })
            let folders = (try? FileManager.default.contentsOfDirectory(at: uploads, includingPropertiesForKeys: nil)) ?? []
            for folder in folders where !known.contains(folder.lastPathComponent) && isOld(folder) {
                try? FileManager.default.removeItem(at: folder)
            }
        }
    }

    /// A file without a record can also be a sign that the database has lost something. So the app does not delete it at once.
    private func isOld(_ folder: URL) -> Bool {
        guard let date = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate else { return false }
        return Clock.now.timeIntervalSince(date) > 30 * 24 * 60 * 60
    }

    func folderName(of url: URL) -> String? {
        path(of: url)?.split(separator: "/").first.map(String.init)
    }

    private func createRoot() throws {
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        var root = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
    }

    /// Takes away the work of all accounts and empties the database.
    ///
    /// The app opens the database before it cleans, so the file of the database stays. Without it, nothing could be saved until the next
    /// start, also no new hand-in. If the app works with a database in the memory, for example on a full phone, the file goes too.
    func removeAll(in container: NSPersistentContainer) {
        let isOpen = container.persistentStoreCoordinator.persistentStore(for: database) != nil
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for url in urls where !isOpen || url.lastPathComponent != databaseFolder.lastPathComponent {
            try? FileManager.default.removeItem(at: url)
        }

        let context = container.newBackgroundContext()
        context.performAndWait {
            for name in container.managedObjectModel.entities.compactMap(\.name) {
                let objects = (try? context.fetch(NSFetchRequest<NSManagedObject>(entityName: name))) ?? []
                guard !objects.isEmpty else { continue }
                context.delete(objects)
                if (try? context.save()) == nil { context.rollback() }
            }
        }
    }

    // MARK: - Address in the database

    /// The path of the app's folder can change with an update. So the database gets only the part of the path inside this folder.
    func saved(_ url: URL?) -> URL? {
        guard let url, let path = path(of: url) else { return url }
        var components = URLComponents()
        components.scheme = Self.scheme
        components.path = "/" + path
        return components.url
    }

    func resolved(_ url: URL?) -> URL? {
        guard let url, url.scheme == Self.scheme else { return url }
        return uploads.appendingPathComponent(String(url.path.dropFirst()), isDirectory: false)
    }

    /// - returns: The path inside the folder of the uploads, or nil for a file in another place.
    func path(of url: URL) -> String? {
        let folder = uploads.path + "/"
        guard url.isFileURL, url.path.hasPrefix(folder) else { return nil }
        return String(url.path.dropFirst(folder.count))
    }
}

private extension File {

    var isFoundAgain: Bool {
        switch context {
        case .submission, .submissionComment: return true
        default: return batchID?.hasPrefix("assignment-") == true
        }
    }
}
