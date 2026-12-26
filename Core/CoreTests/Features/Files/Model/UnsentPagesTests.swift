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

final class UnsentPagesTests: CoreTestCase {

    private final class Page: UIViewController, KeepsUnsentWork {
        var keepsUnsentWork = true
    }

    private var root: UIViewController!

    override func setUp() {
        super.setUp()
        root = UIViewController()
        window.rootViewController = root
    }

    override func tearDown() {
        root = nil
        super.tearDown()
    }

    func test_canLoseSomething_shouldBeTrueForAPageThatDoesNotKeepItsWork() {
        // WHEN there is no page on top
        XCTAssertEqual(UnsentPages.canLoseSomething(env: environment), false)

        // WHEN the page keeps the work
        let page = Page()
        root.present(UINavigationController(rootViewController: page), animated: false)
        XCTAssertEqual(UnsentPages.canLoseSomething(env: environment), false)

        // WHEN something is not saved yet
        page.keepsUnsentWork = false
        XCTAssertEqual(UnsentPages.canLoseSomething(env: environment), true)
    }

    func test_canLoseSomething_whenAnotherPageIsOnTop_shouldLookAtBoth() {
        let page = Page()
        root.present(page, animated: false)
        page.present(UIViewController(), animated: false)

        XCTAssertEqual(UnsentPages.canLoseSomething(env: environment), true)
    }
}
