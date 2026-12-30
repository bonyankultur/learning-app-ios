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
    private unowned let env: AppEnvironment
    private let accounts: SharedHandInAccounts
    private let idleTime: TimeInterval
    private let timeAfterRefusal: TimeInterval
    /// An answer that iOS has kept comes a moment after the connection. Before this time, nothing closes it.
    private var staysOpenUntil: TimeInterval = 0
    private let makeFinder: (LoginSession, NSPersistentContainer, API) -> LostHandInFinder?
    /// By the address of the hand-in, with all who wait for the answer.
    private var newTries: [URL: [(SharedHandInTry) -> Void]] = [:]
    /// The one that has the connection.
    private var running: FileSubmissionAssembly?

    public convenience init(env: AppEnvironment) {
        self.init(env: env, accounts: .init())
    }

    /// - parameters:
    ///   - idleTime: See `BackgroundURLSessionProvider.closeIfIdle`.
    ///   - timeAfterRefusal: The share sheet has the connection then, and iOS would refuse the next one at once too.
    init(
        env: AppEnvironment,
        accounts: SharedHandInAccounts,
        idleTime: TimeInterval = 10,
        timeAfterRefusal: TimeInterval = 1.5,
        makeFinder: @escaping (LoginSession, NSPersistentContainer, API) -> LostHandInFinder? = { .init(account: $0, database: $1, api: $2) }
    ) {
        self.env = env
        self.accounts = accounts
        self.idleTime = idleTime
        self.timeAfterRefusal = timeAfterRefusal
        self.makeFinder = makeFinder
    }

    /// A person has opened an account. If the app was closed by hand during an upload, iOS does not start it for the answer.
    public func accountDidOpen() {
        guard let account = env.currentSession, !env.database.isOnlyInMemory else { return }
        // Also if the connection is there already: the open pages see only what is written through their own database.
        let assembly = accounts.add(account, database: env.database, api: env.api)
        let finder = makeFinder(account, env.database, env.api)
        // Only for work that is on its way an answer can come. The one of another account is not in this database.
        let canAnswerCome = finder?.isAnythingOnItsWay == true || LoginSession.sessions.count > 1
        if running == nil {
            connect(assembly, completion: nil, canAnswerCome: canAnswerCome)
        } else if canAnswerCome {
            stayOpen()
        }
        if let finder { findLostHandIns(finder, assembly: assembly) }
    }

    /// The person can go to another app now and share a file from there.
    public func appDidLeaveFront() {
        closeIfIdle()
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
            return connect(accounts.add(account, database: env.database, api: env.api), completion: completion, canAnswerCome: true)
        }
        guard let assembly = accounts.assembly(of: account) else { return completion() }
        connect(assembly, completion: completion, canAnswerCome: true)
    }

    /// Call it when the login is gone. Its database is deleted, and the same person can log in again and must get a new one.
    public func accountDidClose(_ account: LoginSession) {
        accounts.forget(account)
    }

    /// Sends a failed hand-in of the open account again. Its files are still here, so nobody needs the other app.
    /// - parameters:
    ///   - overNewer: True if the person has said yes to `SharedHandInTry.newerSubmission`.
    ///   - completion: Called on the main thread, for each one who asks. Two pages can show the same hand-in.
    public func tryAgain(_ id: NSManagedObjectID, overNewer: Bool = false, completion: @escaping (SharedHandInTry) -> Void) {
        // The page can have another object for the same database, and only the address is the same in both.
        let database = env.database
        let name = id.uriRepresentation()
        guard let account = env.currentSession, !database.isOnlyInMemory,
              let id = database.persistentStoreCoordinator.managedObjectID(forURIRepresentation: name)
        else { return completion(.noAnswer) }
        if newTries[name] != nil {
            newTries[name]?.append(completion)
            return
        }
        newTries[name] = [completion]
        // The finder of lost hand-ins must not take this one for lost before the uploads run, and the connection must stay.
        let work = accounts.sessionCompletion.begin()
        let end = { [weak self] (result: SharedHandInTry) in
            DispatchQueue.main.async {
                work.end()
                self?.newTries.removeValue(forKey: name)?.forEach { $0(result) }
            }
        }

        let assembly = accounts.assembly(of: account, in: database, api: env.api)
        let repeater = SharedHandInRepeater(id: id, account: account, context: database.newBackgroundContext(), api: env.api)
        repeater.decide(overNewer: overNewer) { [weak self] decision in
            switch decision {
            case .end(let result):
                end(result)
            case .send(let taskIDs):
                guard let self else { return end(.noAnswer) }
                if running == nil { connect(assembly, completion: nil, canAnswerCome: true) }
                guard let provider = running?.backgroundURLSessionProvider else { return end(.noAnswer) }
                provider.cancelUploads(named: taskIDs) { areGone in
                    guard areGone else { return end(.noAnswer) }
                    assembly.start(fileSubmissionID: id, through: provider) { end(.started) }
                }
            }
        }
    }

    private func findLostHandIns(_ finder: LostHandInFinder, assembly: FileSubmissionAssembly) {
        let database = env.database
        finder.start(
            isOpen: { [weak self] in self?.env.database === database },
            isBusy: { [accounts] in accounts.sessionCompletion.isBusy },
            findRunningUploads: { [weak self] completion in
                guard let self else { return }
                if running == nil { connect(assembly, completion: nil, canAnswerCome: true) }
                running?.backgroundURLSessionProvider.findRunningUploads(completion: completion)
            },
            uploadsAreChecked: { [weak self] in self?.closeIfIdle() }
        )
    }

    /// The share sheet cannot send anything while the app has the connection.
    private func closeIfIdle() {
        let time = max(0, staysOpenUntil - ProcessInfo.processInfo.systemUptime)
        running?.backgroundURLSessionProvider.closeIfIdle(after: time) { [accounts] in accounts.sessionCompletion.isBusy }
    }

    private func stayOpen() {
        staysOpenUntil = ProcessInfo.processInfo.systemUptime + idleTime
        closeIfIdle()
    }

    /// - parameters:
    ///   - canAnswerCome: False if nothing of anybody is on its way.
    private func connect(_ assembly: FileSubmissionAssembly, completion: (() -> Void)?, canAnswerCome: Bool) {
        let provider = assembly.backgroundURLSessionProvider
        provider.findObserversCache = { [weak accounts] taskID in
            accounts?.assembly(forTask: taskID)?.uploadProgressObserversCache
        }
        provider.taskDidEnd = { [weak self] in
            DispatchQueue.main.async { self?.stayOpen() }
        }
        provider.didClose = { [weak self, weak assembly] in
            DispatchQueue.main.async {
                // iOS can have had an answer in the meantime, and then there is a new session.
                guard let self, let assembly, self.running === assembly, !assembly.backgroundURLSessionProvider.isOpen else { return }
                self.running = nil
                // It can have come while the old one was closing, and that one gives it to nobody.
                guard self.accounts.sessionCompletion.needsConnection else { return }
                guard assembly.backgroundURLSessionProvider.isRefused else { return self.connect(assembly, completion: nil, canAnswerCome: true) }
                DispatchQueue.main.asyncAfter(deadline: .now() + self.timeAfterRefusal) { [weak self] in
                    guard let self, self.running == nil, self.accounts.sessionCompletion.needsConnection else { return }
                    self.connect(assembly, completion: nil, canAnswerCome: true)
                }
            }
        }
        accounts.sessionCompletion.didBecomeIdle = { [weak self] in self?.stayOpen() }
        running = assembly
        assembly.connectToBackgroundURLSession(completion)
        staysOpenUntil = 0
        if canAnswerCome { stayOpen() } else { closeIfIdle() }
    }
}
