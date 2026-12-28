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

enum PeopleNames {

    /// Three names, and then only how many others there are.
    static func text(_ names: [String]) -> String {
        let rest = names.count - 3
        guard rest > 0 else { return ListFormatter.localizedString(from: names) }
        let shown = names.prefix(3).joined(separator: ", ")
        return String(localized: "\(shown) and \(rest) more", bundle: .core, comment: "Names of people, and how many others")
    }

    /// For pupils of whom nobody knows if they have a login. Nil if there are none.
    static func maybeUnreadText(_ names: [String]) -> String? {
        switch names.count {
        case 0: nil
        case 1: String(localized: "\(names[0]) may not be able to read this message alone.", bundle: .core)
        // So many have all their names in the line.
        case 2...3: String(localized: "These students may not be able to read this message alone: \(text(names).withoutFullStop).", bundle: .core)
        default: String(localized: "\(names.count) students may not be able to read this message alone.", bundle: .core)
        }
    }
}
