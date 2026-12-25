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

/// Our Canvas has no media service, so a recording is sent as a normal file. This gives that file a name that people can read.
public enum RecordingFile {

    /// Moves the recording to a file called `name`. If that is not possible the recording keeps its old place, so it is never lost.
    public static func rename(_ url: URL, to name: String) -> URL {
        let newURL = URL.Directories.temporary
            .appendingPathComponent("recordings", isDirectory: true)
            .appendingPathComponent(UUID.string, isDirectory: true)
            .appendingPathComponent("\(safeName(name)).\(url.pathExtension)")
        do {
            try url.move(to: newURL)
            return newURL
        } catch {
            return url
        }
    }

    static func safeName(_ name: String) -> String {
        let separators = CharacterSet(charactersIn: "/\\:*?\"<>|%#")
            .union(.whitespacesAndNewlines)
            .union(.controlCharacters)
        var result = name
            .components(separatedBy: separators)
            .filter { $0.isNotEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))

        // Canvas gives the name back percent-encoded and the viewer uses that as a file name, which can have 255 bytes.
        // An Arabic letter takes six of them.
        while (result.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "").utf8.count > 200 {
            result.removeLast()
        }
        result = result.trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? MediaCommentType.audio.fileName : result
    }
}

extension MediaCommentType {

    var fileName: String {
        switch self {
        case .audio: String(localized: "Audio", bundle: .core)
        case .video: String(localized: "Video", bundle: .core)
        }
    }
}

public extension UploadManager {

    /// Puts a recorded comment in a batch of its own, ready for `UploadFileComment`.
    /// - parameters:
    ///   - context: The comment that the recording belongs to.
    /// - returns: The ID of the batch.
    func addRecordedComment(type: MediaCommentType, url: URL, context: FileUploadContext) throws -> String {
        let batchID = UUID.string
        let file = try add(url: RecordingFile.rename(url, to: type.fileName), batchID: batchID)
        // Without it, the app would take the recording for a lost file if it ends before the upload starts.
        file.context = context
        try viewContext.save()
        return batchID
    }
}
