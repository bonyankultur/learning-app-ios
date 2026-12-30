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

/// Takes the answers for the files that the share sheet has sent, and hands the work in.
///
/// iOS keeps an answer until the app connects to the uploads, and then gives it one time only. Only the database of the account knows the file. So
/// without that one the app does not connect: the answer would be lost, and the hand-in would look for ever as if it were on its way.
public final class SharedHandInReceiver {
    private let env: AppEnvironment
    private let openDatabase: (LoginSession) -> NSPersistentContainer
    private let makeAssembly: (NSPersistentContainer, API) -> FileSubmissionAssembly
    private var running: (assembly: FileSubmissionAssembly, account: LoginSession, completions: Completions)?

    public convenience init(env: AppEnvironment) {
        self.init(
            env: env,
            openDatabase: { .create(session: $0) },
            makeAssembly: { .makeShareExtensionAssembly(container: $0, api: $1) }
        )
    }

    init(
        env: AppEnvironment,
        openDatabase: @escaping (LoginSession) -> NSPersistentContainer,
        makeAssembly: @escaping (NSPersistentContainer, API) -> FileSubmissionAssembly
    ) {
        self.env = env
        self.openDatabase = openDatabase
        self.makeAssembly = makeAssembly
    }

    /// A person has opened an account. If the app was closed by hand during an upload, iOS does not start it for the answer.
    public func accountDidOpen() {
        guard let account = env.currentSession, running?.account != account, !env.database.isOnlyInMemory else { return }
        connect(to: env.database, api: env.api, account: account, completion: nil)
    }

    /// iOS has an answer. It can have started the app for it, and then there is no window and no account is open. The share sheet works with the account
    /// that was used last, so that one gets the answer. Nothing else of the app opens for it.
    /// - parameters:
    ///   - completion: Called on the main thread when the app has done its work, or at once if the answer must wait for a start that can take it. That is
    ///     so if the database does not open, and before the first unlock of the phone, when nobody can read the accounts.
    public func systemHasAnswer(completion: @escaping () -> Void) {
        guard let account = LoginSession.mostRecent else { return completion() }
        if let running, running.account == account {
            running.completions.add(completion)
            return listen(running.assembly, completions: running.completions)
        }
        let isOpen = account == env.currentSession
        let database = isOpen ? env.database : openDatabase(account)
        guard !database.isOnlyInMemory else { return completion() }
        connect(to: database, api: isOpen ? env.api : API(account), account: account, completion: completion)
    }

    /// Its database is deleted at a logout. The same person can log in again and must get a new one.
    public func accountDidClose(_ account: LoginSession) {
        if running?.account == account { running = nil }
    }

    private func connect(to database: NSPersistentContainer, api: API, account: LoginSession, completion: (() -> Void)?) {
        let assembly = makeAssembly(database, api)
        let completions = Completions()
        if let completion { completions.add(completion) }
        running = (assembly, account, completions)
        listen(assembly, completions: completions)
    }

    private func listen(_ assembly: FileSubmissionAssembly, completions: Completions) {
        assembly.connectToBackgroundURLSession { [weak self, weak assembly] in
            DispatchQueue.main.async {
                completions.callAll()
                if let self, let assembly, self.running?.assembly === assembly { self.running = nil }
            }
        }
    }

    /// iOS wants to hear each of them, also if another account has opened since.
    private final class Completions {
        private var all: [() -> Void] = []

        func add(_ completion: @escaping () -> Void) { all.append(completion) }

        func callAll() {
            let all = all
            self.all = []
            all.forEach { $0() }
        }
    }
}
