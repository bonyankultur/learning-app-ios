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

/// A part of the app that keeps things on the phone which a person has not sent yet, for example the files of a hand-in.
///
/// Each thing belongs to one account, and it may go out only as this account. Save it in `UnsentWorkFolder`.
protocol UnsentWorkKeeper {
    /// - returns: True if a logout of this account would delete something that the person has made and that nobody has got yet.
    func hasUnsentWork(of session: LoginSession) -> Bool
    /// Deletes all that belongs to this account, on the phone only.
    func removeUnsentWork(of session: LoginSession)
}

/// For an object in `AppEnvironment.keptForPerson`. What it holds is only in the memory, and it goes when the person changes or logs out.
public protocol HoldsUnsentWork: AnyObject {
    var hasUnsentWork: Bool { get }
}

/// All unsent work on the phone. A new part of the app that keeps such things gets a place in the list, and nothing else has to change.
enum UnsentWork {

    private static func keepers(env: AppEnvironment) -> [UnsentWorkKeeper] {
        [
            env.uploadManager,
            SharedHandIns(env: env),
            MessageDraftStore(),
            TextDraftStore(),
            UnsentWorkInMemory(env: env)
        ]
    }

    static func exists(of session: LoginSession, env: AppEnvironment) -> Bool {
        keepers(env: env).contains { $0.hasUnsentWork(of: session) }
    }

    static func remove(of session: LoginSession, env: AppEnvironment) {
        keepers(env: env).forEach { $0.removeUnsentWork(of: session) }
    }
}

private struct UnsentWorkInMemory: UnsentWorkKeeper {
    let env: AppEnvironment

    func hasUnsentWork(of session: LoginSession) -> Bool {
        session.uniqueID == env.currentSession?.uniqueID && env.hasUnsentWorkInMemory
    }

    func removeUnsentWork(of session: LoginSession) {
        // It goes with the change of the person.
    }
}

// MARK: - Uploads of the app

extension UploadManager: UnsentWorkKeeper {

    /// - returns: True also if the database of the uploads did not open. Nobody can say what waits in it.
    func hasUnsentWork(of session: LoginSession) -> Bool {
        guard !database.isOnlyInMemory else { return true }
        let context = database.newBackgroundContext()
        return context.performAndWait {
            files(of: session, in: context).contains { $0.isUnsent }
        }
    }

    func removeUnsentWork(of session: LoginSession) {
        UnsentWorkFolder.shared.rememberLogout(of: session)
        let context = database.newBackgroundContext()
        context.performAndWait {
            let files = files(of: session, in: context)
            guard !files.isEmpty else { return }

            let taskIDs = files.compactMap { $0.taskID }
            if !taskIDs.isEmpty {
                backgroundSession.getAllTasks { tasks in
                    tasks.filter { $0.taskID.map(taskIDs.contains) == true }.forEach { $0.cancel() }
                }
            }
            files.compactMap { $0.localFileURL }.forEach { try? UnsentWorkFolder.shared.remove($0) }
            context.delete(files)
            try? context.save()
        }
        localNotifications.removeFailedNotification(of: session)
        NotificationCenter.default.post(name: .unsentCommentsDidChange, object: nil)
    }

    private func files(of session: LoginSession, in context: NSManagedObjectContext) -> [File] {
        let files: [File] = context.fetch(NSPredicate(format: "%K != nil", #keyPath(File.batchID)))
        return files.filter { $0.user?.belongs(to: session) == true }
    }
}

private extension File {

    var isUnsent: Bool {
        switch context {
        case .submission: return true
        // The server can have the file, but not the comment. A comment that has arrived leaves nothing here. Only the files of older
        // versions stayed, and those have no record beside them.
        case .submissionComment: return uploadError != nil || !isUploaded || UnsentWorkFolder.shared.hasRecord(of: self)
        // The files that the person has chosen for a task, but has not handed in
        default: return batchID?.hasPrefix("assignment-") == true
        }
    }
}

extension File.User {

    /// The view of a child is not a login. Its work ends with the login of the parent.
    func belongs(to session: LoginSession) -> Bool {
        belongs(to: File.User(session: session))
    }

    func belongs(to account: File.User) -> Bool {
        let person = account.baseURL.appendingPathComponent("users").appendingPathComponent(account.id)
        return savedForm == account.savedForm || (account.masquerader == nil && masquerader == person)
    }
}

// MARK: - Hand-ins from the share sheet

/// They are in the database of the account, and the logout deletes that one. Only their files lie in another place.
struct SharedHandIns: UnsentWorkKeeper {
    let env: AppEnvironment

    /// - returns: True also if the app cannot read all that this person has here. Something can wait in it.
    func hasUnsentWork(of session: LoginSession) -> Bool {
        let database = database(of: session)
        let aside = AsideAccountDatabase(database: databaseURL(of: session))
        guard database?.isOnlyInMemory != true, !aside.hasUnsettledOnes, !aside.isMoving else { return true }
        return read(database) { handIns in
            handIns.contains { !$0.isSubmitted && !$0.isHiddenOnDashboard }
        } ?? false
    }

    func removeUnsentWork(of session: LoginSession) {
        LocalNotificationsInteractor().removeFailedNotification(of: session)
        let database = database(of: session)
        LostSharedCopies().deleteFilesOfUnreadDatabases(of: session, isOnlyInMemory: database?.isOnlyInMemory == true)
        read(database) { handIns in
            for item in handIns.flatMap(\.files) {
                try? FileManager.default.removeItem(at: item.localFileURL)
            }
        }
    }

    @discardableResult
    private func read<T>(_ database: NSPersistentContainer?, _ block: ([FileSubmission]) -> T) -> T? {
        guard let database else { return nil }
        let context = database.newBackgroundContext()
        return context.performAndWait { block(context.fetch() as [FileSubmission]) }
    }

    private func database(of session: LoginSession) -> NSPersistentContainer? {
        if session == env.currentSession { return env.database }
        return FileManager.default.fileExists(atPath: databaseURL(of: session).path) ? .create(session: session) : nil
    }

    private func databaseURL(of session: LoginSession) -> URL {
        URL.Directories.databaseURL(appGroup: Bundle.main.appGroupID(), session: session)
    }
}
