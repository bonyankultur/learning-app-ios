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

/// Finds the account that has shared a file. A person can share a file and then open another account before the upload ends.
///
/// The name of an upload is the address of its file in the database, and the address begins with the number of that database. So an answer never
/// gets into the database of somebody else, and the work goes out with the login of the account that has shared it.
final class SharedHandInAccounts {
    private struct Entry {
        let account: LoginSession
        let databaseID: String
        let database: NSPersistentContainer
        let assembly: FileSubmissionAssembly
    }

    private let databaseURL: (LoginSession) -> URL
    private let openDatabase: (LoginSession) -> NSPersistentContainer
    private let makeAssembly: (NSPersistentContainer, API, BackgroundSessionCompletion) -> FileSubmissionAssembly
    /// All accounts work for the same call of iOS.
    let sessionCompletion: BackgroundSessionCompletion

    /// The answers do not come on the main thread. Nothing is opened inside the lock, because that can take seconds.
    private let lock = NSLock()
    private var entries: [Entry] = []
    /// Databases that nobody has here, or that did not open a moment ago, and the time until when the app does not look for them again. An upload can
    /// tell its progress many times in a second.
    private var pauses: [String: TimeInterval] = [:]
    private static let pauseAfterFault: TimeInterval = 10

    init(
        databaseURL: @escaping (LoginSession) -> URL = { URL.Directories.databaseURL(appGroup: Bundle.main.appGroupID(), session: $0) },
        openDatabase: @escaping (LoginSession) -> NSPersistentContainer = { .create(session: $0) },
        makeAssembly: @escaping (NSPersistentContainer, API, BackgroundSessionCompletion) -> FileSubmissionAssembly = {
            .makeShareExtensionAssembly(container: $0, api: $1, backgroundSessionCompletion: $2)
        },
        sessionCompletion: BackgroundSessionCompletion = .init()
    ) {
        self.databaseURL = databaseURL
        self.openDatabase = openDatabase
        self.makeAssembly = makeAssembly
        self.sessionCompletion = sessionCompletion
    }

    /// The account is open in the app. Its answers go through this database from now on.
    func add(_ account: LoginSession, database: NSPersistentContainer, api: API) -> FileSubmissionAssembly {
        let assembly = makeAssembly(database, api, sessionCompletion)
        lock.withLock { save(assembly, of: account, database: database) }
        return assembly
    }

    /// The account can have been opened once more since, for example by the download at night, and then it has another object for the same database.
    func assembly(of account: LoginSession, in database: NSPersistentContainer, api: API) -> FileSubmissionAssembly {
        lock.withLock { entries.first { $0.account == account && $0.database === database }?.assembly } ?? add(account, database: database, api: api)
    }

    /// - returns: Nil if the database does not open.
    func assembly(of account: LoginSession) -> FileSubmissionAssembly? {
        lock.withLock { entries.first { $0.account == account }?.assembly } ?? open(account)
    }

    /// - returns: Nil if the account has left the phone, or if its database does not open.
    func assembly(forTask taskID: String?) -> FileSubmissionAssembly? {
        guard let databaseID = taskID.flatMap(URL.init(string:))?.host()?.lowercased(), !databaseID.isEmpty else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        let (known, isPaused) = lock.withLock {
            (entries.first { $0.databaseID == databaseID }?.assembly, pauses[databaseID].map { $0 > now } == true)
        }
        if known != nil || isPaused { return known }

        let account = LoginSession.sessions.first { savedDatabaseID(of: $0) == databaseID }
        let assembly = account.flatMap(open)
        if assembly == nil {
            lock.withLock { pauses[databaseID] = account == nil ? .infinity : now + Self.pauseAfterFault }
        }
        return assembly
    }

    /// Call it after the login is gone from the list. Then an answer that comes at the same time cannot open the account again. A child's view goes
    /// without a word when its parent logs out, and it has the key of the parent.
    func forget(_ account: LoginSession) {
        let sessions = LoginSession.sessions
        lock.withLock { entries.removeAll { $0.account == account || !sessions.contains($0.account) } }
    }

    // MARK: - Private helpers

    private func open(_ account: LoginSession) -> FileSubmissionAssembly? {
        let database = openDatabase(account)
        guard !database.isOnlyInMemory else { return nil }
        let assembly = makeAssembly(database, API(account), sessionCompletion)
        return lock.withLock {
            // The person can have opened it in the meantime, or have logged out.
            if let known = entries.first(where: { $0.account == account })?.assembly { return known }
            guard LoginSession.sessions.contains(account) else { return nil }
            save(assembly, of: account, database: database)
            return assembly
        }
    }

    private func save(_ assembly: FileSubmissionAssembly, of account: LoginSession, database: NSPersistentContainer) {
        entries.removeAll { $0.account == account }
        pauses = [:]
        guard let databaseID = database.persistentStoreCoordinator.persistentStores.first?.identifier else { return }
        entries.append(Entry(account: account, databaseID: databaseID.lowercased(), database: database, assembly: assembly))
    }

    /// Only the head of the file is read. The database does not open for it.
    private func savedDatabaseID(of account: LoginSession) -> String? {
        let url = databaseURL(account)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let head = try? NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url)
        return (head?[NSStoreUUIDKey] as? String)?.lowercased()
    }
}
