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

import Core

extension Core.User {

    /// The first name is enough for a parent: "Amina". Two children with the same first name get the first letter of
    /// their last name too: "Hamza S." and "Hamza T.".
    func childName(among children: [Core.User]) -> String {
        let words = shortName.split(separator: " ")
        guard let first = words.first else { return shortName }

        let hasSameFirstName = children.contains { child in
            child.id != id && child.shortName.split(separator: " ").first == first
        }
        guard hasSameFirstName, words.count > 1, let initial = words.last?.first else { return String(first) }
        return "\(first) \(initial)."
    }
}
