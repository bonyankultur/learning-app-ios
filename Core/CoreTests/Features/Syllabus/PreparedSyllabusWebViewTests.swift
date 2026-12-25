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

final class PreparedSyllabusWebViewTests: CoreTestCase {

    private var testee: PreparedSyllabusWebView!

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    func test_take_shouldGiveTheWebViewOnce() {
        testee = .init()

        XCTAssertNotNil(PreparedSyllabusWebView.take())
        XCTAssertNil(PreparedSyllabusWebView.take())
    }

    func test_take_whenOwnerIsGone_shouldGiveNothing() {
        testee = .init()

        testee = nil

        XCTAssertNil(PreparedSyllabusWebView.take())
    }

    func test_syllabusTab_shouldTakeTheWebViewWhenItOpens() {
        testee = .init()
        let controller = SyllabusTabViewController.create(context: .course("1"), courseID: "1", env: environment)

        controller.view.layoutIfNeeded()

        XCTAssertNil(PreparedSyllabusWebView.take())
    }
}
