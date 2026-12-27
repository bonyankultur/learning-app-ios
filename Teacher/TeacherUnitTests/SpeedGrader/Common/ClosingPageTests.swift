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
@testable import Teacher
import TestsFoundation
import UIKit
import XCTest

final class ClosingPageTests: TeacherTestCase {

    private final class Page: UIViewController {
        var isGoing = false
        override var isBeingDismissed: Bool { isGoing }
    }

    func test_isClosing_shouldKnowItFromThePageAround() {
        let around = Page()
        let inside = UIViewController()
        around.addChild(inside)
        XCTAssertEqual(inside.isClosing, false)

        around.isGoing = true

        XCTAssertEqual(inside.isClosing, true)
    }

    func test_showLineOnTopPage_whileThePageCloses_shouldWait() {
        let page = Page()
        page.isGoing = true
        window.rootViewController = page
        var askedCount = 0

        // WHEN
        environment.showLineOnTopPage {
            askedCount += 1
            return "some line"
        }
        // THEN
        XCTAssertEqual(askedCount, 0)

        // WHEN
        page.isGoing = false
        // THEN
        waitUntil(5, shouldFail: true) { askedCount == 1 }
        XCTAssertEqual(page.snackBarOnScreen().visibleSnack, "some line")
    }
}
