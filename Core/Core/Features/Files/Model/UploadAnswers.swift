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

/// The answers of a file server, until their upload has ended. One answer can come in several pieces, and a piece alone cannot be read.
///
/// The system can close the app between two pieces and start it again for the next one. So the pieces are also in a folder on the phone.
final class UploadAnswers {
    private let folder: URL
    private var pieces: [String: Data] = [:]

    init(folder: URL = URL.Directories.caches.appendingPathComponent("UploadAnswers", isDirectory: true)) {
        self.folder = folder
    }

    func add(_ piece: Data, taskID: String?) {
        guard let taskID else { return }
        pieces[taskID, default: Data()].append(piece)

        let url = folder.appendingPathComponent(taskID)
        guard let file = try? FileHandle(forWritingTo: url) else {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? piece.write(to: url)
            return
        }
        defer { try? file.close() }
        _ = try? file.seekToEnd()
        try? file.write(contentsOf: piece)
    }

    /// Gives the answer and forgets it.
    /// - returns: What came since the start of the app, and what came in all. After a new start the system can bring the first pieces again,
    ///   and then only the first of the two can be read. Empty for an answer without a body.
    func take(taskID: String?) -> [Data] {
        guard let taskID else { return [] }
        let url = folder.appendingPathComponent(taskID)
        defer { try? FileManager.default.removeItem(at: url) }
        let sinceStart = pieces.removeValue(forKey: taskID)
        let all = try? Data(contentsOf: url)
        return [sinceStart, all == sinceStart ? nil : all].compactMap { $0 }
    }
}
