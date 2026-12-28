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

/// What the app is made from. The list is a file in the app, so the page works without a network. See scripts/licences.py.
struct Licences: Decodable, Equatable {

    struct Part: Decodable, Equatable {
        let name: String
        let version: String?
        let licence: String
        let text: String

        var subtitle: String { [version, licence].compactMap { $0 }.joined(separator: " · ") }

        /// The lines of a licence are made for paper. On a phone they would break twice. No word changes.
        var paragraphs: [String] {
            text
                .replacingOccurrences(of: "\r\n", with: "\n")
                // In some texts, an empty line holds a space.
                .replacingOccurrences(of: "\n[ \t]+(?=\n)", with: "\n", options: .regularExpression)
                .components(separatedBy: "\n\n")
                .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
                .filter { !$0.isEmpty }
        }
    }

    /// The code that the whole app comes from.
    let app: Part
    let parts: [Part]

    static func load(from bundle: Bundle = .core) -> Licences? {
        bundle.url(forResource: "licences", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Licences.self, from: $0) }
    }
}
