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
import UIKit

/// The camera and the library give a photo or a film no name that people can read. A teacher sees the name beside the work, so the app
/// gives it one.
public enum PickedMedia {

    /// The last folder of each file here. Only with it, a name is one of ours and can get a number.
    static let folderName = "picked"

    static var photoName: String { String(localized: "Picture", bundle: .core) }
    static var filmName: String { String(localized: "Film", bundle: .core) }

    /// - parameters:
    ///   - pathExtension: See `PhoneFileKinds.photoExtension`.
    public static func save(_ photo: UIImage, pathExtension: String = "jpg") throws -> URL {
        try photo.write(to: makeFolder(), nameIt: photoName, pathExtension: pathExtension)
    }

    /// The system deletes its own file soon, so this makes a copy.
    public static func save(filmAt url: URL) throws -> URL {
        let copy = makeFolder().appendingPathComponent("\(filmName).\(url.pathExtension.lowercased())", isDirectory: false)
        try url.copy(to: copy)
        return copy
    }

    /// - returns: The file with a number behind its name if one of `names` is the same. A file with a name of its own keeps it.
    static func withFreeName(_ url: URL, among names: [String]) -> URL {
        let folder = url.deletingLastPathComponent()
        guard folder.lastPathComponent == folderName, names.contains(url.lastPathComponent) else { return url }

        let name = url.deletingPathExtension().lastPathComponent
        let numbers = (2...).lazy.map { "\(name) \($0).\(url.pathExtension)" }
        guard let freeName = numbers.first(where: { !names.contains($0) }) else { return url }
        let newURL = folder.appendingPathComponent(freeName, isDirectory: false)
        do {
            try url.move(to: newURL)
            return newURL
        } catch {
            return url
        }
    }

    /// Whether the app can have given this name by itself, with or without a number. Then two files with it can be different things.
    static func canBeGiven(_ fileName: String) -> Bool {
        let name = (fileName as NSString).deletingPathExtension
        return [photoName, filmName, MediaCommentType.audio.fileName].contains { given in
            if name == given { return true }
            guard name.hasPrefix(given + " ") else { return false }
            return Int(name.dropFirst(given.count + 1)) != nil
        }
    }

    private static func makeFolder() -> URL {
        URL.Directories.temporary
            .appendingPathComponent(UUID.string, isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
    }
}
