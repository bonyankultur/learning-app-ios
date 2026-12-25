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
/// comes after the others: each class with its courses "S6/Reading" and "S6/Writing" directly after it, in the order in which the school made
/// them. Canvas counts its ids upwards, so the ids give that order.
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

    func sort<Item>(_ items: [Item], by key: (Item) -> (id: String, code: String)) -> [Item] {
        let places = items.map { item in
            let (id, code) = key(item)
            return Place(id: id, code: code, position: positions[id] ?? .max)
        }
        let firstIDs = Dictionary(places.map { ($0.classCode, $0.id) }) { $0.isLowerID(than: $1) ? $0 : $1 }

        return zip(items, places)
            .sorted { first, second in
                first.1.isBefore(second.1, firstIDs: firstIDs)
            }
            .map { $0.0 }
    }
}

extension [Course] {

    /// For a list that the server gives by name, such as the courses of a parent's child.
    public var inSchoolOrder: [Course] {
        guard let database = first?.managedObjectContext else { return self }
        return SchoolOrder(savedIn: database).sort(self) { ($0.id, $0.courseCode ?? "") }
    }
}

private struct Place {
    let id: String
    let code: String
    let position: Int

    /// The same for a class and its courses.
    var classCode: String {
        code.split(separator: "/").first.map(String.init) ?? "no code " + id
    }

    /// - parameter firstIDs: The lowest id of each class with its courses, by the code of the class.
    func isBefore(_ other: Place, firstIDs: [String: String]) -> Bool {
        if position != other.position { return position < other.position }

        if classCode != other.classCode {
            return (firstIDs[classCode] ?? id).isLowerID(than: firstIDs[other.classCode] ?? other.id)
        }
        let isClass = code == classCode
        let isOtherClass = other.code == other.classCode
        if isClass != isOtherClass { return isClass }
        return id.isLowerID(than: other.id)
    }
}

private extension String {

    /// Compares numbers as numbers, so "9" is before "10".
    func isLowerID(than other: String) -> Bool {
        compare(other, options: .numeric) == .orderedAscending
    }
}
