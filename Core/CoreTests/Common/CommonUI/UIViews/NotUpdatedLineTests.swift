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
import TestsFoundation
import XCTest

final class NotUpdatedLineTests: CoreTestCase {

    func test_showNotUpdatedLine_shouldMakeRoomForOneLineAndGiveItBack() throws {
        let page = UIViewController()
        let list = UIScrollView()
        list.contentInset.bottom = 7
        window.rootViewController = page
        let lines = { page.view.subviews.compactMap { $0 as? NotUpdatedLine } }

        // WHEN
        page.showNotUpdatedLine(true, under: list)
        page.showNotUpdatedLine(true, under: list)
        page.view.layoutIfNeeded()
        // THEN
        XCTAssertEqual(lines().count, 1)
        let height = try XCTUnwrap(lines().first?.bounds.height)
        XCTAssertGreaterThan(height, 16)
        XCTAssertEqual(list.contentInset.bottom, 7 + height)

        // WHEN
        page.showNotUpdatedLine(false, under: list)
        // THEN
        XCTAssertEqual(lines().count, 0)
        XCTAssertEqual(list.contentInset.bottom, 7)
    }
}
