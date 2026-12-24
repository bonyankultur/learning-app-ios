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
@testable import Parent
import TestsFoundation
import XCTest

final class ChildNameTests: ParentTestCase {

    func test_childName_shouldBeFirstName() {
        let child1 = makeChild(id: "7", name: "first1 middle last1")
        let child2 = makeChild(id: "42", name: "first2 last1")

        XCTAssertEqual(child1.childName(among: [child1, child2]), "first1")
        XCTAssertEqual(child2.childName(among: []), "first2")
    }

    func test_childName_whenAnotherChildHasSameFirstName_shouldHaveInitialOfLastName() {
        let child1 = makeChild(id: "7", name: "first middle Some")
        let child2 = makeChild(id: "42", name: "first Other")
        let child3 = makeChild(id: "100", name: "first")
        let children = [child1, child2, child3]

        XCTAssertEqual(children.map { $0.childName(among: children) }, ["first S.", "first O.", "first"])
    }

    // MARK: - Private helpers

    private func makeChild(id: String, name: String) -> Core.User {
        Core.User.save(.make(id: ID(id), name: name, short_name: name), in: databaseClient)
    }
}
