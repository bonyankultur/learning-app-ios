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

/// The order of classes and courses, the same on every page.
///
/// The school gives each course a place, and Canvas keeps it with the person as "dashboard positions". A course without a place
/// comes after the others, in the order of the codes, because "S6" is then directly before its courses "S6/Reading" and "S6/Writing".
struct SchoolOrder {
    /// By the id of the course.
    private let positions: [String: Int]

    init(positions: [String: Int]) {
        self.positions = positions
    }

    /// The order of the first page, from its saved cards.
    init(savedIn database: NSManagedObjectContext) {
        let cards: [DashboardCard] = database.fetch()
        positions = Dictionary(cards.map { ($0.id, $0.position) }) { first, _ in first }
    }

    func sort<Item>(_ items: [Item], by key: (Item) -> (id: String, code: String, name: String)) -> [Item] {
        let itemsWithKeys = items.map { (item: $0, key: key($0)) }
        return itemsWithKeys
            .sorted { isBefore($0.key, $1.key) }
            .map(\.item)
    }

    private func isBefore(_ first: (id: String, code: String, name: String), _ second: (id: String, code: String, name: String)) -> Bool {
        let firstPosition = positions[first.id] ?? .max
        let secondPosition = positions[second.id] ?? .max
        if firstPosition != secondPosition { return firstPosition < secondPosition }

        for (firstText, secondText) in [(first.code, second.code), (first.name, second.name)] {
            let result = firstText.localizedStandardCompare(secondText)
            if result != .orderedSame { return result == .orderedAscending }
        }
        return first.id < second.id
    }
}
