//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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

class DefaultViewProviderTests: CoreTestCase {

    func testDefaultViewPresentation() {
        let testee = MockDefaultViewProviderViewController()
        let splitView = UISplitViewController()
        let navController = UINavigationController(rootViewController: testee)

        splitView.viewControllers = [navController, UIViewController()]
        splitView.addChild(navController)

        testee.showDefaultDetailViewIfNeeded()
        XCTAssertTrue(router.lastRoutedTo("/empty"))
    }

    func test_defaultView_whenADiscussionIsOpenBesideIt_shouldComeOnlyIfNothingIsWritten() {
        for (answer, isShown) in [(false, true), (true, false), (nil, false)] as [(Bool?, Bool)] {
            router.calls = []
            let columns = makeColumns()
            columns.webView.answer = answer

            columns.testee.showDefaultDetailViewIfNeeded()

            XCTAssertEqual(router.lastRoutedTo("/empty"), isShown)
            XCTAssertEqual(router.presented, nil)
        }
    }

    func test_defaultView_whenThePersonHasGoneOnBeforeThePageAnswers_shouldNotCome() {
        router.calls = []
        let columns = makeColumns()
        columns.webView.isSlow = true
        columns.testee.showDefaultDetailViewIfNeeded()

        columns.testee.navigationController?.pushViewController(UIViewController(), animated: false)
        columns.webView.giveAnswer()

        XCTAssertEqual(router.calls.isEmpty, true)
    }

    func testPresentationFromDetailViewDoesNothing() {
        let testee = MockDefaultViewProviderViewController()
        let splitView = UISplitViewController()
        splitView.viewControllers = [UIViewController(), UINavigationController(rootViewController: testee)]

        testee.showDefaultDetailViewIfNeeded()
        XCTAssertTrue(router.calls.isEmpty)
    }

    func testPresentationOutsideSplitViewDoesNothing() {
        let testee = MockDefaultViewProviderViewController()

        testee.showDefaultDetailViewIfNeeded()
        XCTAssertTrue(router.calls.isEmpty)
    }

    // MARK: - Private helpers

    private final class WideColumns: UISplitViewController {
        override var isCollapsed: Bool { false }
    }

    private func makeColumns() -> (split: UISplitViewController, testee: UIViewController, webView: DiscussionPageStub.WebView) {
        let discussion = DiscussionPageStub.make(env: environment)
        let testee = MockDefaultViewProviderViewController()
        let left = UINavigationController(rootViewController: testee)
        let split = WideColumns()
        split.viewControllers = [left, UINavigationController(rootViewController: discussion.page)]
        split.addChild(left)
        return (split, testee, discussion.webView)
    }
}

class MockDefaultViewProviderViewController: UIViewController, DefaultViewProvider {
    var defaultViewRoute: DefaultViewRouteParameters? { "/empty" }
    func setDefaultViewRoute(_ route: DefaultViewRouteParameters?) {}
}
