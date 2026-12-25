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

@testable import Core
import XCTest

final class GradeListTogglesPositionTests: XCTestCase {

    func test_isOnScreen_beforeTheFirstLayout_shouldBeTrue() {
        // WHEN nothing is known
        var testee = GradeListTogglesPosition(originalTop: 0, top: nil, height: 0)
        // THEN
        XCTAssertEqual(testee.isOnScreen, true)

        // WHEN the place is known before the height
        testee = GradeListTogglesPosition(originalTop: 200, top: 200, height: 0)
        // THEN
        XCTAssertEqual(testee.isOnScreen, true)

        // WHEN the list loads again and the toggles are away for a moment
        testee = GradeListTogglesPosition(originalTop: 200, top: nil, height: 50)
        // THEN
        XCTAssertEqual(testee.isOnScreen, true)
    }

    func test_isOnScreen_whenPersonScrolls() {
        // WHEN a part of the toggles is still there
        var testee = GradeListTogglesPosition(originalTop: 200, top: 151, height: 50)
        // THEN
        XCTAssertEqual(testee.isOnScreen, true)

        // WHEN they are away
        testee = GradeListTogglesPosition(originalTop: 200, top: 149, height: 50)
        // THEN
        XCTAssertEqual(testee.isOnScreen, false)
    }
}
