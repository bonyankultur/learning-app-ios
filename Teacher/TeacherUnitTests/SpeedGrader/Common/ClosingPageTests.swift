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

    func test_showLineOnTopPage_whileAQuestionIsOpen_shouldWaitForTheAnswer() {
        let page = UIViewController()
        window.rootViewController = page
        page.present(UIAlertController(title: "some title", message: nil, preferredStyle: .alert), animated: false)
        XCTAssertEqual(environment.topViewController is UIAlertController, true)
        var askedCount = 0

        // WHEN the question stays longer than any animation
        environment.showLineOnTopPage({
            askedCount += 1
            return "some line"
        }, triesLeft: 1)
        let isLater = expectation(description: "Some time has passed")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { isLater.fulfill() }
        wait(for: [isLater], timeout: 5)
        // THEN
        XCTAssertEqual(askedCount, 0)

        // WHEN
        page.dismiss(animated: false)
        // THEN
        waitUntil(5, shouldFail: true) { askedCount == 1 }
        XCTAssertEqual(page.snackBarOnScreen().visibleSnack, "some line")
    }

    func test_showLineOnTopPage_whileAMenuIsOpen_shouldWaitUntilItCloses() {
        final class SomeContextMenuViewController: UIViewController {}
        let page = UIViewController()
        window.rootViewController = page
        page.present(SomeContextMenuViewController(), animated: false)
        XCTAssertEqual(environment.topViewController is SomeContextMenuViewController, true)

        // WHEN
        environment.showLineOnTopPage({ "some line" }, triesLeft: 1)
        // THEN
        XCTAssertEqual(page.snackBarOnScreen().visibleSnack, nil)

        // WHEN
        page.dismiss(animated: false)
        // THEN
        waitUntil(5, shouldFail: true) { page.snackBarOnScreen().visibleSnack == "some line" }
    }
}
