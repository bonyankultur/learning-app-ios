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
@testable import Student
import TestsFoundation
import XCTest

final class StudentTabBarControllerTests: StudentTestCase {

    private static let messages = "TabBar.inboxTab"

    override func tearDown() {
        TabBarBadgeCounts.unreadMessageCount = 0
        super.tearDown()
    }

    func test_tabs_whenPupilHasOwnLogin_shouldHaveMessages() {
        let testee = makeController()

        XCTAssertEqual(testee.viewControllers?.count, 5)
        XCTAssertEqual(identifiers(of: testee).contains(Self.messages), true)
    }

    func test_tabs_whenItIsChildView_shouldHaveMessages() {
        env.userDefaults?.landingPath = "/conversations"
        env.currentSession = currentSession.childView(of: .make(id: "42"))

        let testee = makeController()

        XCTAssertEqual(testee.viewControllers?.count, 5)
        XCTAssertEqual(identifiers(of: testee).contains(Self.messages), true)
        XCTAssertEqual(testee.selectedIndex, 4)
    }

    func test_tabs_whenItIsTheTestStudent_shouldHaveNoMessages() {
        TabBarBadgeCounts.unreadMessageCount = 7
        env.userDefaults?.landingPath = "/conversations"
        env.currentSession = .make(masquerader: URL(string: "https://canvas.instructure.com/fake-students/1"))

        let testee = makeController()

        XCTAssertEqual(identifiers(of: testee).contains(Self.messages), false)
        XCTAssertEqual(TabBarBadgeCounts.unreadMessageCount, 0)
        XCTAssertEqual(testee.selectedIndex, 0)
    }

    // MARK: - Links to a tab

    func test_openTab_shouldOpenTheTabOfThePage() {
        let testee = makeController()

        for (path, tab) in [
            "/calendar": "TabBar.calendarTab",
            "/to-do": "TabBar.todoTab",
            "/notifications": "TabBar.notificationsTab",
            "/conversations": "TabBar.inboxTab",
            "/": "TabBar.dashboardTab"
        ] {
            XCTAssertEqual(testee.openTab(for: path), true, path)
            XCTAssertEqual(testee.selectedViewController?.tabBarItem.accessibilityIdentifier, tab, path)
        }
    }

    func test_openTab_whenItIsTheTestStudent_shouldNotOpenAnotherTabForTheMessages() {
        env.currentSession = .make(masquerader: URL(string: "https://canvas.instructure.com/fake-students/1"))
        let testee = makeController()

        XCTAssertEqual(testee.openTab(for: "/conversations"), false)
        XCTAssertEqual(testee.selectedIndex, 0)
    }

    func test_linkInTheApp_shouldOpenTheTabAndNotAPageOnTop() {
        let testee = makeController()
        let window = show(testee)
        let page = PageSpy()

        for (link, tab) in [
            ("/calendar", "TabBar.calendarTab"),
            ("/conversations/", "TabBar.inboxTab"),
            ("/notifications", "TabBar.notificationsTab"),
            ("/", "TabBar.dashboardTab")
        ] {
            academicRouter.route(to: link, from: page)
            XCTAssertEqual(testee.selectedViewController?.tabBarItem.accessibilityIdentifier, tab, link)
        }
        XCTAssertNil(page.shown)
        window.rootViewController = nil
    }

    func test_linkInTheApp_whenItBelongsToAnotherApp_shouldOpenAsBefore() {
        let testee = makeController()
        let window = show(testee)
        testee.selectedIndex = 4
        var others: [String?] = []
        let router = Router(routes: []) { url, _, _, _ in others.append(url.scheme) }

        // WHEN
        for link in ["bankid:///?a=b", "otherapp://some.domain.com/calendar"] { router.route(to: link, from: testee) }
        // THEN
        XCTAssertEqual(others, ["bankid", "otherapp"])
        XCTAssertEqual(testee.selectedIndex, 4)

        // WHEN the scheme is one of this app
        router.route(to: "canvas-courses://some.domain.com/calendar", from: testee)
        // THEN
        XCTAssertEqual(others.count, 2)
        XCTAssertEqual(testee.selectedIndex, 1)
        window.rootViewController = nil
    }

    func test_linkInTheApp_whenItIsTheListOfGroups_shouldOpenTheOverviewOnlyForAPupil() {
        let testee = makeController()
        let window = show(testee)
        testee.selectedIndex = 1
        var others = 0
        let router = Router(routes: []) { _, _, _, _ in others += 1 }

        // WHEN
        env.app = .teacher
        router.route(to: "/groups", from: testee)
        // THEN
        XCTAssertEqual(others, 1)
        XCTAssertEqual(testee.selectedIndex, 1)

        // WHEN
        env.app = .student
        router.route(to: "/groups", from: testee)
        // THEN
        XCTAssertEqual(others, 1)
        XCTAssertEqual(testee.selectedIndex, 0)
        window.rootViewController = nil
    }

    func test_linkInTheApp_whenItIsChildView_shouldOpenTheTabsOfThePupilButNoNewMessage() {
        env.currentSession = currentSession.childView(of: .make(id: "42"))
        let testee = makeController()
        let window = show(testee)
        let page = PageSpy()

        // WHEN
        academicRouter.route(to: "/conversations", from: page)
        // THEN
        XCTAssertEqual(testee.selectedViewController?.tabBarItem.accessibilityIdentifier, Self.messages)

        // WHEN
        academicRouter.route(to: "/calendar", from: page)
        academicRouter.route(to: "/conversations/compose", from: page)
        // THEN
        XCTAssertEqual(testee.selectedViewController?.tabBarItem.accessibilityIdentifier, "TabBar.calendarTab")
        XCTAssertNil(page.shown)
        window.rootViewController = nil
    }

    func test_linkInTheApp_whenThePageOnlyHasTheAddressOfATab_shouldOpenThatPage() {
        let testee = makeController()
        let window = show(testee)
        testee.selectedIndex = 4

        for link in ["/courses", "/calendar?event_id=42"] {
            let page = PageSpy()
            academicRouter.route(to: link, from: page)
            XCTAssertNotNil(page.shown, link)
        }
        XCTAssertEqual(testee.selectedIndex, 4)
        window.rootViewController = nil
    }

    func test_linkInTheApp_whenSomethingIsNotSent_shouldAskFirst() throws {
        let testee = makeController()
        let window = show(testee)
        let page = PageSpy()
        testee.present(page, animated: false)
        waitUntil(5, shouldFail: true) { page.viewIfLoaded?.window != nil && !page.isBeingPresented }

        // WHEN
        academicRouter.route(to: "/calendar", from: page)
        // THEN
        XCTAssertEqual(testee.selectedIndex, 0)
        XCTAssertNotNil(testee.presentedViewController)
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, "Anything that you have not sent or saved is lost.")

        // WHEN
        (alert.actions.last as? AlertAction)?.handler?(AlertAction())
        // THEN
        waitUntil(5, shouldFail: true) { testee.selectedIndex == 1 }
        XCTAssertNil(testee.presentedViewController)
        window.rootViewController = nil
    }

    // MARK: - Private helpers

    private final class PageSpy: UIViewController {
        var shown: UIViewController?
        override func show(_ page: UIViewController, sender: Any?) { shown = page }
    }

    /// The environment does not keep the window.
    private func show(_ controller: UIViewController) -> UIWindow {
        let window = UIWindow.inTestScene()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        env.window = window
        return window
    }

    private func makeController() -> StudentTabBarController {
        let controller = StudentTabBarController(isLearnerDashboardEnabledOnInstance: false)
        controller.loadViewIfNeeded()
        return controller
    }

    private func identifiers(of controller: StudentTabBarController) -> [String] {
        controller.viewControllers?.compactMap { $0.tabBarItem.accessibilityIdentifier } ?? []
    }
}
