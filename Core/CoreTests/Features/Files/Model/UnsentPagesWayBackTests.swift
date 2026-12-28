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
import UIKit
import XCTest

/// Each way that takes a discussion away. The real web page is not on the screen here: a stand-in gives its answer.
final class UnsentPagesWayBackTests: CoreTestCase {

    private var page: UIViewController!
    private var webView: DiscussionPageStub.WebView!
    private var first: UIViewController!
    private var navigation: CoreNavigationController!

    override func setUp() {
        super.setUp()
        let discussion = DiscussionPageStub.make(env: environment)
        page = discussion.page
        webView = discussion.webView
        first = .init()
        navigation = .init(rootViewController: first)
        navigation.pushViewController(page, animated: false)
    }

    override func tearDown() {
        page = nil
        webView = nil
        first = nil
        navigation = nil
        super.tearDown()
    }

    // MARK: - Leave

    func test_leave_whenThePersonOnlyReads_shouldAskNothing() {
        var leaveCount = 0
        webView.answer = false

        UnsentPages.askBeforeLeaving(navigation) { leaveCount += 1 }

        XCTAssertEqual(leaveCount, 1)
        XCTAssertEqual(router.presented, nil)
    }

    func test_leave_whenAnAnswerIsWrittenOrThePageSaysNothing_shouldLeaveOnlyWhenThePersonSaysSo() throws {
        for answer in [true, nil] as [Bool?] {
            var leaveCount = 0
            webView.answer = answer
            router.viewControllerCalls = []

            UnsentPages.askBeforeLeaving(page) { leaveCount += 1 }
            XCTAssertEqual(leaveCount, 0)

            try closeWithoutSaving()
            XCTAssertEqual(leaveCount, 1)
        }
    }

    func test_leave_whenThereIsNoDiscussion_shouldLeaveAtOnce() {
        var leaveCount = 0

        UnsentPages.askBeforeLeaving(first) { leaveCount += 1 }

        XCTAssertEqual(leaveCount, 1)
    }

    // MARK: - Back

    func test_backButton_shouldBeAskedFromTheMomentThePageAppears() {
        UnsentPages.watchTheWayBack(of: page, env: environment)

        XCTAssertNotNil(page.navigationItem.backAction)
        XCTAssertNil(first.navigationItem.backAction)
    }

    func test_backButton_whenTheDiscussionIsInsideAnotherPage_shouldBeThatOfTheOuterPage() {
        let outer = UIViewController()
        outer.addChild(page)
        navigation.setViewControllers([first, outer], animated: false)

        UnsentPages.watchTheWayBack(of: page, env: environment)

        XCTAssertNotNil(outer.navigationItem.backAction)
    }

    func test_swipeBack_whenThePersonOnlyReads_shouldGoBackByItself() {
        webView.answer = false

        XCTAssertEqual(beginsToSwipe, false)

        XCTAssertEqual(navigation.viewControllers, [first])
        XCTAssertEqual(router.presented, nil)
    }

    func test_swipeBack_whenAnAnswerIsWritten_shouldAskFirst() throws {
        webView.answer = true

        XCTAssertEqual(beginsToSwipe, false)
        XCTAssertEqual(navigation.viewControllers, [first, page])

        try closeWithoutSaving()
        XCTAssertEqual(navigation.viewControllers, [first])
    }

    func test_swipeBack_onAnotherPage_shouldBeginAsBefore() {
        navigation.setViewControllers([first, UIViewController()], animated: false)

        XCTAssertEqual(beginsToSwipe, true)
    }

    // MARK: - Columns and tabs

    func test_anotherRowInTheLeftColumn_whenAnAnswerIsWritten_shouldAskFirst() throws {
        let split = WideSplit()
        let detail = CoreNavigationController(rootViewController: page)
        split.viewControllers = [CoreNavigationController(rootViewController: UIViewController()), detail]
        let next = CoreNavigationController(rootViewController: UIViewController())
        webView.answer = true

        split.showDetailViewController(next, sender: nil)
        XCTAssertEqual(split.viewControllers.last, detail)

        try closeWithoutSaving()
        XCTAssertEqual(split.viewControllers.last, next)
    }

    func test_secondTapOnTheTab_whenAnAnswerIsWritten_shouldAskFirst() throws {
        let tabs = UITabBarController()
        tabs.viewControllers = [navigation, UIViewController()]
        webView.answer = true

        XCTAssertEqual(tabs.asksBeforeSecondTap(on: navigation), true)
        XCTAssertEqual(navigation.viewControllers, [first, page])

        try closeWithoutSaving()
        waitUntil(5, shouldFail: true) { navigation.viewControllers == [first] }
        XCTAssertEqual(tabs.asksBeforeSecondTap(on: navigation), false)
    }

    // MARK: - Private helpers

    private var beginsToSwipe: Bool {
        navigation.loadViewIfNeeded()
        return navigation.interactivePopGestureRecognizer.map { navigation.gestureRecognizerShouldBegin($0) } ?? true
    }

    private func closeWithoutSaving() throws {
        let question = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(question.title, "Close without saving?")
        let close = try XCTUnwrap(question.actions.last as? AlertAction)
        close.handler?(close)
    }

    private final class WideSplit: CoreSplitViewController {
        override var isCollapsed: Bool { false }
    }
}
