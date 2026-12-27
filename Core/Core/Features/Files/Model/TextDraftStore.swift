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

/// Keeps a text that a person writes for an assignment, on this phone only, until it has arrived. The app never sends it by itself.
struct TextDraftStore {

    /// One place on a page where a person writes.
    struct Place: Equatable {
        enum Kind: String {
            case handIn, comment, matrixNote
        }

        let kind: Kind
        let assignmentID: String
        /// The student whose work it is about. A teacher can write a comment to each one.
        let userID: String
        /// The criterion, for a note in the matrix.
        var part: String?

        fileprivate var fileName: String {
            let part = part?.addingPercentEncoding(withAllowedCharacters: .alphanumerics).map { "-" + $0 } ?? ""
            return "\(kind.rawValue)-\(assignmentID)-\(userID)\(part).json"
        }
    }

    private struct Draft: Codable {
        let owner: MessageDraft.Owner
        let text: String
    }

    private static let name = "TextDrafts"

    private let folder: UnsentWorkFolder

    init(folder: UnsentWorkFolder = .shared) {
        self.folder = folder
    }

    func text(at place: Place, of session: LoginSession) -> String? {
        read(url(of: place, session: session))?.text
    }

    /// - returns: False if the phone could not save it, for example because it is full. The last saved text stays then.
    @discardableResult
    func save(_ text: String, at place: Place, of session: LoginSession) -> Bool {
        do {
            // Only this folder has the protection of the phone and is not in the backup.
            _ = try folder.folder(named: Self.name, of: session)
            let draft = Draft(owner: .init(session: session), text: text)
            try JSONEncoder().encode(draft).write(to: url(of: place, session: session), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    func remove(at place: Place, of session: LoginSession) {
        try? FileManager.default.removeItem(at: url(of: place, session: session))
    }

    // MARK: - Private helpers

    private var root: URL { folder.root.appendingPathComponent(Self.name, isDirectory: true) }

    private func url(of place: Place, session: LoginSession) -> URL {
        root
            .appendingPathComponent(session.uniqueID, isDirectory: true)
            .appendingPathComponent(place.fileName, isDirectory: false)
    }

    private func read(_ url: URL) -> Draft? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Draft.self, from: $0) }
    }
}

// MARK: - Logout

extension TextDraftStore: UnsentWorkKeeper {

    func hasUnsentWork(of session: LoginSession) -> Bool {
        !urls(of: session).isEmpty
    }

    func removeUnsentWork(of session: LoginSession) {
        urls(of: session).forEach { try? FileManager.default.removeItem(at: $0) }
    }

    /// Also the texts from the view of a child, because that ends with the login of the parent.
    private func urls(of session: LoginSession) -> [URL] {
        contents(of: root).flatMap { account in
            let isOwn = account.lastPathComponent == session.uniqueID
            return contents(of: account).filter { $0.pathExtension == "json" && (isOwn || read($0)?.owner.belongs(to: session) == true) }
        }
    }

    private func contents(of url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
    }
}
