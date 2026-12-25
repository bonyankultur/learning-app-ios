//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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

extension UploadManager {

    /**
     Copies the file at `url` to the background session's shared container (or if not available then to the folder of the unsent work).
     - returns: The new url of the file.
     */
    public func copyFileToSharedContainer(_ url: URL) throws -> URL {
        guard let containerID = backgroundSession.configuration.sharedContainerIdentifier,
              let container = URL.Directories.sharedContainer(appGroup: containerID)
        else {
            return try UnsentWorkFolder.shared.add(url)
        }
        let newURL = container
            .appendingPathComponent("uploads", isDirectory: true)
            .appendingPathComponent(UUID.string, isDirectory: true)
            .appendingPathComponent(url.lastPathComponent)
        try url.copy(to: newURL)
        return newURL
    }

    /**
     Creates a CoreData `File` in the database, assigns the given `url` to it and updates its size. The file belongs to the person on the screen.
     */
    @discardableResult
    @objc
    public func add(url: URL, batchID: String) throws -> File {
        try add(url: url, batchID: batchID, of: environment.sessionOnScreen)
    }

    /// - parameters:
    ///   - owner: The person who has chosen the file. The nightly download changes the account for some time, so a page must say whose it is.
    func add(url: URL, batchID: String, of owner: LoginSession?) throws -> File {
        let others: [File] = viewContext.fetch(NSPredicate(format: "%K == %@", #keyPath(File.batchID), batchID))
        let url = PickedMedia.withFreeName(url, among: others.map(\.filename))
        // First the copy: if the phone is full, there must be no record of a file that is not there.
        let uploadURL = try self.copyFileToSharedContainer(url)
        let file: File = viewContext.insert()
        file.filename = url.lastPathComponent
        file.localFileURL = uploadURL
        file.batchID = batchID
        file.size = uploadURL.lookupFileSize()
        file.createdAt = Date()
        if let owner {
            file.user = File.User(session: owner)
        }
        do {
            try viewContext.save()
        } catch {
            viewContext.delete(file)
            try? UnsentWorkFolder.shared.remove(uploadURL)
            throw error
        }
        return file
    }

    /**
     Removes the matching `File` from the context and tries to delete the assigned file from the local storage.
     */
    func delete(user: File.User, batchID: String, in context: NSManagedObjectContext) {
        context.performAndWait {
            let files: [File] = context.fetch(predicate(user: user, batchID: batchID))
            for file in files {
                guard let url = file.localFileURL else { continue }
                try? UnsentWorkFolder.shared.remove(url)
            }
            context.delete(files)
            try? context.save()
        }
    }
}
