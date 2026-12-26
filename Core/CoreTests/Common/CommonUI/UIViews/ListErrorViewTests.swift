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

final class ListErrorViewTests: CoreTestCase {

    private var testee: ListErrorView!

    override func setUp() {
        super.setUp()
        testee = .init()
        testee.isHidden = true
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    func test_update_shouldShowOneErrorForTheReason() {
        // WHEN there is no network
        testee.update(isShown: true, error: URLError(.notConnectedToInternet))
        testee.update(isShown: true, error: URLError(.notConnectedToInternet))
        // THEN
        XCTAssertEqual(testee.isHidden, false)
        XCTAssertEqual(testee.content, .failure(.noNetwork))
        XCTAssertEqual(testee.subviews.count, 1)

        // WHEN the server has a fault
        testee.update(isShown: true, error: nil)
        // THEN
        XCTAssertEqual(testee.content, .failure(.serverFault))
        XCTAssertEqual(testee.subviews.count, 1)

        // WHEN the page has something to show
        testee.update(isShown: false, error: nil)
        // THEN
        XCTAssertEqual(testee.isHidden, true)
    }

    func test_update_withMessage_shouldShowIt() {
        testee.update(message: "some message")

        XCTAssertEqual(testee.isHidden, false)
        XCTAssertEqual(testee.content, .message("some message"))
    }
}
