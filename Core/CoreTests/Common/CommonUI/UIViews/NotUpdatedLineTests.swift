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

    func test_showCannotSaveLine_shouldShowTheWholeText() throws {
        let page = UIViewController()
        let list = UIScrollView()
        window.rootViewController = page

        // WHEN the database is there
        page.showCannotSaveLine(false, under: list)
        // THEN
        XCTAssertEqual(page.view.subviews.contains { $0 is NotUpdatedLine }, false)

        // WHEN the app works from memory
        page.showCannotSaveLine(true, under: list)
        page.view.layoutIfNeeded()
        // THEN
        let line = try XCTUnwrap(page.view.subviews.lazy.compactMap { $0 as? NotUpdatedLine }.first)
        let label = try XCTUnwrap(line.subviews.lazy.compactMap { $0 as? UILabel }.first)
        XCTAssertEqual(label.text, "The app can’t save everything right now. The storage may be full. Close the app and open it again.")
        XCTAssertEqual(label.numberOfLines, 0)
        XCTAssertEqual(list.contentInset.bottom, line.bounds.height)
    }

    /// The first page has room for one of them only.
    func test_firstPageLine_shouldPreferTheOneOfTheMemory() {
        XCTAssertEqual(FirstPageLine(isNotUpdated: true, isOnlyInMemory: true), .cannotSave)
        XCTAssertEqual(FirstPageLine(isNotUpdated: false, isOnlyInMemory: true), .cannotSave)
        XCTAssertEqual(FirstPageLine(isNotUpdated: true, isOnlyInMemory: false), .notUpdated)
        XCTAssertEqual(FirstPageLine(isNotUpdated: false, isOnlyInMemory: false), nil)
    }
}
