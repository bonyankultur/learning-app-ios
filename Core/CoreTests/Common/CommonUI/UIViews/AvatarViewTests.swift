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

final class AvatarViewTests: XCTestCase {

    private var testee: AvatarView!

    override func setUp() {
        super.setUp()
        testee = AvatarView()
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    func test_layout_whenOnlyFrameIsSet_shouldBeRound() {
        // WHEN it gets its first size
        testee.frame = CGRect(x: 6, y: 6, width: 36, height: 36)
        testee.layoutIfNeeded()
        // THEN
        XCTAssertEqual(testee.subviews.map(\.layer.cornerRadius), [18, 18])

        // WHEN the size changes
        testee.frame = CGRect(x: 6, y: 6, width: 50, height: 50)
        testee.layoutIfNeeded()
        // THEN
        XCTAssertEqual(testee.subviews.map(\.layer.cornerRadius), [25, 25])
    }

    func test_hasBorder() throws {
        let label = try XCTUnwrap(testee.subviews.compactMap { $0 as? UILabel }.first)
        XCTAssertGreaterThan(label.layer.borderWidth, 0)

        testee.hasBorder = false
        XCTAssertEqual(label.layer.borderWidth, 0)

        testee.hasBorder = true
        XCTAssertGreaterThan(label.layer.borderWidth, 0)
    }
}
