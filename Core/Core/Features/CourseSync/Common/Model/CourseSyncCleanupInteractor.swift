//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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
import CombineSchedulers
import Foundation

public struct CourseSyncCleanupInteractor {
    private let applicationOfflineFolder: URL
    private let sharedOfflineFolder: URL?

    public init(appGroup: String? = Bundle.main.appGroupID(), session: LoginSession) {
        let sessionId = session.uniqueID

        applicationOfflineFolder = URL
            .Directories
            .documents
            .appendingPathComponent(sessionId, isDirectory: true)
            .appendingPathComponent("Offline", isDirectory: true)

        if let appGroup,
           let sharedContainer = URL.Directories.sharedContainer(appGroup: appGroup) {
            sharedOfflineFolder = sharedContainer
                .appendingPathComponent("Documents", isDirectory: true)
                .appendingPathComponent(sessionId, isDirectory: true)
                .appendingPathComponent("Offline", isDirectory: true)
        } else {
            sharedOfflineFolder = nil
        }
    }

    /// Deletes offline folders with all files inside them on a background thread.
    /// - parameters:
    ///   - scheduler: Never a queue that runs several steps at once. There the end can come before the deletion, and then the files of the
    ///     person stay on the phone after the logout.
    public func clean(
        scheduler: AnySchedulerOf<DispatchQueue> = DispatchQueue(
            label: "com.instructure.icanvas.offline-cleanup",
            qos: .utility
        ).eraseToAnyScheduler()
    ) -> AnyPublisher<Void, Never> {
        Just(())
            .receive(on: scheduler)
            .handleEvents(receiveOutput: { deleteBothFolders() })
            .eraseToAnyPublisher()
    }

    /// For accounts that have just left the list on the phone without a logout of their own, for example the child's views of a parent.
    ///
    /// The name of a folder has no port, so two accounts can share one. The folder of an account that is still in the list stays.
    /// - parameters:
    ///   - savedSessions: Nil if nobody can read the list. Then nothing is deleted.
    static func deleteFolders(
        of removed: Set<LoginSession>,
        savedSessions: Set<LoginSession>? = LoginSession.savedSessions(),
        queue: DispatchQueue = DispatchQueue(label: "com.instructure.icanvas.offline-cleanup", qos: .utility)
    ) {
        guard let savedSessions else { return }
        let names = LostOfflineFolders.namesToKeep(of: savedSessions)
        let cleaners = removed
            .filter { !names.contains($0.uniqueID.lowercased()) }
            .map { CourseSyncCleanupInteractor(session: $0) }
        queue.async { cleaners.forEach { $0.deleteBothFolders() } }
    }

    private func deleteBothFolders() {
        try? FileManager.default.removeItem(at: applicationOfflineFolder)

        if let sharedOfflineFolder {
            try? FileManager.default.removeItem(at: sharedOfflineFolder)
        }
    }
}
