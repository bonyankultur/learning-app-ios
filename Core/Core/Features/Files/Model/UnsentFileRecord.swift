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

/// What the database knows about a file that waits, once more beside the file.
///
/// If a new version of the app cannot take over the old database, the app starts with an empty one. It makes the records of the waiting
/// files again from here.
struct UnsentFileRecord: Codable {
    /// Inside the folder of the uploads
    let path: String
    let batchID: String
    let user: File.User?
    let context: FileUploadContext?
    let filename: String
    let size: Int
    let createdAt: Date?
    /// The server has the file already, but not the hand-in or the comment that it belongs to.
    let fileID: String?
    let uploadError: String?

    /// - returns: Nil for a file that does not wait in our folder.
    init?(file: File, path: String?) {
        guard let path, let batchID = file.batchID else { return nil }
        self.path = path
        self.batchID = batchID
        user = file.user
        context = file.context
        filename = file.filename
        size = file.size
        createdAt = file.createdAt
        fileID = file.id
        uploadError = file.uploadError
    }

    func write(to file: File, url: URL) {
        file.localFileURL = url
        file.batchID = batchID
        file.user = user
        file.context = context
        file.filename = filename
        file.size = size
        file.createdAt = createdAt
        file.id = fileID
        // An upload that was on its way has lost its place in the database, so the person must try again.
        file.uploadError = uploadError
            ?? (context == nil ? nil : String(localized: "There was an unexpected error. Please try again.", bundle: .core))
    }
}

extension UnsentWorkFolder {

    private var records: URL { root.appendingPathComponent("records", isDirectory: true) }

    /// Called each time the database saves the file.
    func saveRecord(of file: File) {
        guard let url = recordURL(of: file) else { return }
        guard !file.isDeleted, let record = UnsentFileRecord(file: file, path: file.localFileURL.flatMap(path)) else {
            return removeRecord(of: file)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // The progress of an upload is saved many times, and then nothing changes here.
        guard let data = try? encoder.encode(record), data != (try? Data(contentsOf: url)) else { return }
        try? FileManager.default.createDirectory(at: records, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    func hasRecord(of file: File) -> Bool {
        recordURL(of: file).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    func removeRecord(of file: File) {
        guard let url = recordURL(of: file) else { return }
        setStoppedByLogin(false, for: file)
        try? FileManager.default.removeItem(at: url)
    }

    /// Makes the records in the database again if it has lost them.
    func restoreLostRecords(in context: NSManagedObjectContext) {
        context.performAndWait {
            let request = NSFetchRequest<File>(entityName: String(describing: File.self))
            request.predicate = NSPredicate(format: "%K != nil", #keyPath(File.localFileURL))
            // Without an answer of the database, all records look lost.
            guard let files = try? context.fetch(request) else { return }

            let known = Set(files.compactMap { recordURL(of: $0)?.lastPathComponent })
            let urls = (try? FileManager.default.contentsOfDirectory(at: records, includingPropertiesForKeys: nil)) ?? []
            for url in urls where url.pathExtension == "json" && !known.contains(url.lastPathComponent) {
                guard let data = try? Data(contentsOf: url),
                      let record = try? JSONDecoder().decode(UnsentFileRecord.self, from: data)
                else { continue }
                let copy = uploads.appendingPathComponent(record.path, isDirectory: false)
                if record.fileID != nil || FileManager.default.fileExists(atPath: copy.path) {
                    record.write(to: context.insert(), url: copy)
                } else {
                    try? FileManager.default.removeItem(at: url)
                }
            }
            if context.hasChanges { try? context.save() }
        }
    }

    // MARK: - Stopped because the login had ended

    /// Only this work may go out by itself after the next login. The mark is beside the file and not in the database, whose model would
    /// have to change for it.
    func setStoppedByLogin(_ isStopped: Bool, for file: File) {
        guard let url = loginMarkURL(of: file) else { return }
        if isStopped {
            try? FileManager.default.createDirectory(at: records, withIntermediateDirectories: true)
            try? Data().write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func isStoppedByLogin(_ file: File) -> Bool {
        loginMarkURL(of: file).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    private func loginMarkURL(of file: File) -> URL? {
        recordURL(of: file)?.deletingPathExtension().appendingPathExtension("login")
    }

    private func recordURL(of file: File) -> URL? {
        guard let url = file.localFileURL, let name = folderName(of: url) else { return nil }
        return records.appendingPathComponent(name + ".json", isDirectory: false)
    }
}
