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

import Foundation

/// Offline files of people who have logged out. Older versions of the app now and then left them on the phone, see `CourseSyncCleanupInteractor`.
///
/// The app looks for them one time. It must do so before an account opens: then nobody can log in between the list of the accounts and the
/// deletion.
public struct LostOfflineFolders {
    private static let doneKey = "hasDeletedLostOfflineFolders"
    private static let offlineName = "Offline"
    /// Beside the folders of the accounts. It has no folder with the name above, so it is never taken for an account.
    private static let trashName = "DeletedOffline"

    private let roots: [URL]
    private let defaults: UserDefaults
    private let savedSessions: () -> Set<LoginSession>?
    private let queue: DispatchQueue

    public init() {
        let shared = Bundle.main.appGroupID()
            .flatMap { URL.Directories.sharedContainer(appGroup: $0) }?
            .appendingPathComponent("Documents", isDirectory: true)
        self.init(
            roots: [URL.Directories.documents, shared].compactMap { $0 },
            defaults: .standard,
            savedSessions: { LoginSession.savedSessions() }
        )
    }

    /// - parameters:
    ///   - savedSessions: Nil if nobody can read them. Then nothing is deleted.
    init(
        roots: [URL],
        defaults: UserDefaults,
        savedSessions: @escaping () -> Set<LoginSession>?,
        queue: DispatchQueue = DispatchQueue(label: "com.instructure.icanvas.lost-offline-folders", qos: .utility)
    ) {
        self.roots = roots
        self.defaults = defaults
        self.savedSessions = savedSessions
        self.queue = queue
    }

    /// The folders get another place at once, which is quick, and the files go away in the background. If the app ends before that, or if
    /// something fails, the next start goes on.
    public func deleteOnce() {
        guard !defaults.bool(forKey: Self.doneKey), let sessions = savedSessions() else { return }
        let names = Self.namesToKeep(of: sessions)
        let areAllMoved = roots.map { moveLostFolders(in: $0, namesToKeep: names) }.allSatisfy { $0 }

        queue.async { [roots, defaults] in
            let areAllDeleted = roots
                .map { $0.appendingPathComponent(Self.trashName, isDirectory: true) }
                .map(Self.delete)
                .allSatisfy { $0 }
            if areAllMoved, areAllDeleted { defaults.set(true, forKey: Self.doneKey) }
        }
    }

    /// An account that must log in again is still in the list. The parent of a child's view stays too, also if only the view is saved.
    static func namesToKeep(of sessions: Set<LoginSession>) -> Set<String> {
        Set(withParents(sessions).map { $0.uniqueID.lowercased() })
    }

    static func withParents(_ sessions: Set<LoginSession>) -> [LoginSession] {
        let parents = sessions.compactMap { session -> LoginSession? in
            guard let baseURL = session.originalBaseURL, let userID = session.originalUserID else { return nil }
            return LoginSession(baseURL: baseURL, userID: userID, userName: "")
        }
        return Array(sessions) + parents
    }

    // MARK: - Private helpers

    /// - returns: False if a folder of somebody else can still be there.
    private func moveLostFolders(in root: URL, namesToKeep: Set<String>) -> Bool {
        let files = FileManager.default
        guard files.fileExists(atPath: root.path) else { return true }
        guard let folders = try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return false }

        let trash = root.appendingPathComponent(Self.trashName, isDirectory: true)
        var areAllMoved = true
        for folder in folders where !namesToKeep.contains(folder.lastPathComponent.lowercased()) {
            // Only what a logout deletes too. Other things can be in the same folder.
            let offline = folder.appendingPathComponent(Self.offlineName, isDirectory: true)
            guard files.fileExists(atPath: offline.path) else { continue }
            do {
                try files.createDirectory(at: trash, withIntermediateDirectories: true)
                try files.moveItem(at: offline, to: trash.appendingPathComponent(UUID.string, isDirectory: true))
            } catch {
                areAllMoved = false
            }
        }
        return areAllMoved
    }

    private static func delete(_ folder: URL) -> Bool {
        try? FileManager.default.removeItem(at: folder)
        return !FileManager.default.fileExists(atPath: folder.path)
    }
}
