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
///
/// There is one connection for all accounts of the phone, see `SharedHandInAccounts`.
public final class SharedHandInReceiver {
    private let env: AppEnvironment
    private let accounts: SharedHandInAccounts
    private let idleTime: TimeInterval
    private let makeFinder: (LoginSession, NSPersistentContainer, API) -> LostHandInFinder?
    /// The one that has the connection.
    private var running: FileSubmissionAssembly?

    public convenience init(env: AppEnvironment) {
        self.init(env: env, accounts: .init())
    }

    /// - parameters:
    ///   - idleTime: See `BackgroundURLSessionProvider.closeIfIdle`.
    init(
        env: AppEnvironment,
        accounts: SharedHandInAccounts,
        idleTime: TimeInterval = 10,
        makeFinder: @escaping (LoginSession, NSPersistentContainer, API) -> LostHandInFinder? = { .init(account: $0, database: $1, api: $2) }
    ) {
        self.env = env
        self.accounts = accounts
        self.idleTime = idleTime
        self.makeFinder = makeFinder
    }

    /// A person has opened an account. If the app was closed by hand during an upload, iOS does not start it for the answer.
    public func accountDidOpen() {
        guard let account = env.currentSession, !env.database.isOnlyInMemory else { return }
        // Also if the connection is there already: the open pages see only what is written through their own database.
        let assembly = accounts.add(account, database: env.database, api: env.api)
        let finder = makeFinder(account, env.database, env.api)
        // An answer comes a moment after the connection, and only for work that is on its way.
        let time = finder?.isAnythingOnItsWay == true ? idleTime : 0
        if running == nil { connect(assembly, completion: nil, closeAfter: time) }
        if let finder { findLostHandIns(finder, assembly: assembly) }
    }

    /// The person can go to another app now and share a file from there.
    public func appDidLeaveFront() {
        closeIfIdle(after: 0)
    }

    /// iOS has an answer. It can have started the app for it, and then there is no window and no account is open. The share sheet works with the account
    /// that was used last, so that one opens for this work. Nothing else of the app opens for it.
    /// - parameters:
    ///   - completion: Called on the main thread when the app has done its work, or at once if the answer must wait for a start that can take it. That is
    ///     so if the database does not open, and before the first unlock of the phone, when nobody can read the accounts.
    public func systemHasAnswer(completion: @escaping () -> Void) {
        if let running { return running.connectToBackgroundURLSession(completion) }
        guard let account = LoginSession.mostRecent else { return completion() }
        guard account != env.currentSession else {
            guard !env.database.isOnlyInMemory else { return completion() }
            return connect(accounts.add(account, database: env.database, api: env.api), completion: completion, closeAfter: idleTime)
        }
        guard let assembly = accounts.assembly(of: account) else { return completion() }
        connect(assembly, completion: completion, closeAfter: idleTime)
    }

    /// Call it when the login is gone. Its database is deleted, and the same person can log in again and must get a new one.
    public func accountDidClose(_ account: LoginSession) {
        accounts.forget(account)
    }

    private func findLostHandIns(_ finder: LostHandInFinder, assembly: FileSubmissionAssembly) {
        let database = env.database
        finder.start(
            isOpen: { [weak self] in self?.env.database === database },
            isBusy: { [accounts] in accounts.sessionCompletion.isBusy },
            findRunningUploads: { [weak self] completion in
                guard let self else { return }
                if running == nil { connect(assembly, completion: nil, closeAfter: idleTime) }
                running?.backgroundURLSessionProvider.findRunningUploads(completion: completion)
            },
            uploadsAreChecked: { [weak self] in self?.closeIfIdle(after: 0) }
        )
    }

    /// The share sheet cannot send anything while the app has the connection.
    private func closeIfIdle(after time: TimeInterval) {
        running?.backgroundURLSessionProvider.closeIfIdle(after: time) { [accounts] in accounts.sessionCompletion.isBusy }
    }

    private func connect(_ assembly: FileSubmissionAssembly, completion: (() -> Void)?, closeAfter time: TimeInterval) {
        let provider = assembly.backgroundURLSessionProvider
        provider.findObserversCache = { [weak accounts] taskID in
            accounts?.assembly(forTask: taskID)?.uploadProgressObserversCache
        }
        provider.taskDidEnd = { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.closeIfIdle(after: self.idleTime)
            }
        }
        provider.didClose = { [weak self, weak assembly] in
            DispatchQueue.main.async {
                // iOS can have had an answer in the meantime, and then there is a new session.
                if let self, let assembly, self.running === assembly, !assembly.backgroundURLSessionProvider.isOpen { self.running = nil }
            }
        }
        accounts.sessionCompletion.didBecomeIdle = { [weak self] in
            guard let self else { return }
            closeIfIdle(after: idleTime)
        }
        running = assembly
        assembly.connectToBackgroundURLSession(completion)
        closeIfIdle(after: time)
    }
}
