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

import UIKit

/// A copy of a saved file for other apps, with the name that the person gave the file. The saved file keeps the name from Canvas.
public struct SharedFile {
    /// All copies are in here, each in a folder of its own, so that two files can have the same name.
    static let allCopies = URL.Directories.temporary.appendingPathComponent("shared-files", isDirectory: true)

    let url: URL
    private var ownFolder: URL { url.deletingLastPathComponent() }

    init(copying saved: URL, name: String) throws {
        let folder = Self.allCopies.appendingPathComponent(Foundation.UUID().uuidString, isDirectory: true)
        url = folder.appendingPathComponent(Self.fileName(name, of: saved), isDirectory: false)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try FileManager.default.copyItem(at: saved, to: url)
        } catch {
            remove()
            throw error
        }
    }

    /// The sheet of the system with this copy. The copy goes when the person is done.
    func makeShareSheet() -> UIActivityViewController {
        let sheet = CoreActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.completionWithItemsHandler = { activity, isCompleted, _, _ in
            // After a cancelled activity the person is back at the choice of apps, and the next one needs the copy.
            if isCompleted || activity == nil { remove() }
        }
        return sheet
    }

    func remove() {
        try? FileManager.default.removeItem(at: ownFolder)
    }

    /// Call it at the start of the app. The app can end while a file is being shared, and then its copy stays.
    public static func removeAll() {
        try? FileManager.default.removeItem(at: allCopies)
    }

    /// Call it when a person has left, after their pages have closed. The next person on the phone has no use for the files that they opened.
    public static func removeAll(openedBy sessions: some Sequence<LoginSession>) {
        removeAll()
        for session in sessions {
            // `FileDetailsViewController` saves them there. It gets them again if they are gone.
            try? FileManager.default.removeItem(at: URL.Directories.temporary.appendingPathComponent(session.uniqueID, isDirectory: true))
        }
    }

    /// Other apps look at the end of the name to see what kind of file it is, so it gets the end of the saved file if it has another one.
    static func fileName(_ name: String, of saved: URL) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        var name = name
            .components(separatedBy: forbidden)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        // A name that begins with a dot is hidden.
        while name.hasPrefix(".") { name.removeFirst() }
        guard !name.isEmpty else { return saved.lastPathComponent }

        let end = saved.pathExtension.isEmpty ? "" : "." + saved.pathExtension
        if !end.isEmpty, name.lowercased().hasSuffix(end.lowercased()) {
            name.removeLast(end.count)
        }
        // The system allows 255 bytes, and one letter can have more than one.
        while name.utf8.count + end.utf8.count > 255 { name.removeLast() }
        return name.isEmpty ? saved.lastPathComponent : name + end
    }
}
