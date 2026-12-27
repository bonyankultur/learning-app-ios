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

/// The lists of a class hold the names of pupils, and they have no place in the private cloud of a teacher. The app gets them again from the
/// server.
///
/// The mark is on the folder of the account, so it counts for all in it: each file of the database, also one that is made later, and the files
/// for offline use.
public enum AccountBackup {
    static let errorName = "Backup mark failed"

    /// For each account that is saved on the phone, at each start. One that nobody opens can still have a folder from an older version.
    public static func keepSavedAccountsOut() {
        keepOut(LoginSession.savedSessions() ?? [], in: URL.Directories.documents)
    }

    static func keepOut(_ sessions: Set<LoginSession>, in documents: URL) {
        LostOfflineFolders.withParents(sessions)
            .map { documents.appendingPathComponent($0.uniqueID, isDirectory: true) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .forEach(keepOut)
    }

    /// Makes the folder if there is none yet, so that it has the mark before the first file.
    static func keepOut(_ folder: URL) {
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try folder.setResourceValues(values)
        } catch {
            // Before the first unlock of the phone it is no fault, and the next start sets it.
            guard !UnsentWorkFolder.shared.isLocked else { return }
            // Without the reason, because it has the path, and the path has the number of the account.
            RemoteLogger.shared.logError(name: errorName)
        }
    }
}
