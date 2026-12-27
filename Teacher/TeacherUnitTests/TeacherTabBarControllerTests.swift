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
import XCTest

final class TeacherTabBarControllerTests: TeacherTestCase {

    private var testee: TeacherTabBarController!

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    // MARK: - Tabs

    func test_tabs_shouldFollowTheStartPageOfThePerson() {
        environment.userDefaults?.landingPath = "/conversations"

        testee = makeController()

        XCTAssertEqual(tabs, ["TabBar.dashboardTab", "TabBar.calendarTab", "TabBar.todoTab", "TabBar.inboxTab"])
        XCTAssertEqual(testee.selectedIndex, 3)
    }

    func test_tabs_whenOnlyTeachersHaveALogin_shouldBeTheCoursesAndTheCalendar() {
        useSchool(["pupils": false])
        environment.userDefaults?.landingPath = "/conversations"

        testee = makeController()

        XCTAssertEqual(tabs, ["TabBar.dashboardTab", "TabBar.calendarTab"])
        XCTAssertEqual(testee.selectedIndex, 0)
        XCTAssertEqual(testee.openTab(for: "/to-do"), false)
        XCTAssertEqual(testee.openTab(for: "/conversations"), false)
        XCTAssertEqual(testee.openTab(for: "/calendar"), true)
        XCTAssertEqual(testee.selectedIndex, 1)
    }

    private var tabs: [String?] {
        testee.viewControllers?.map(\.tabBarItem.accessibilityIdentifier) ?? []
    }

    // MARK: - Links to a tab

    func test_openTab_shouldOpenTheTabOfThePage() {
        testee = makeController()

        for (path, tab) in [
            "/calendar": "TabBar.calendarTab",
            "/to-do": "TabBar.todoTab",
            "/conversations": "TabBar.inboxTab",
            "/": "TabBar.dashboardTab"
        ] {
            XCTAssertEqual(testee.openTab(for: path), true, path)
            XCTAssertEqual(testee.selectedViewController?.tabBarItem.accessibilityIdentifier, tab, path)
        }
    }

    func test_openTab_whenATeacherHasNoSuchTab_shouldStayOnTheTab() {
        testee = makeController()
        XCTAssertEqual(testee.openTab(for: "/calendar"), true)

        XCTAssertEqual(testee.openTab(for: "/notifications"), false)

        XCTAssertEqual(testee.selectedIndex, 1)
    }

    func test_linkInTheApp_shouldOpenTheTabAndNotAPageOnTop() {
        testee = makeController()
        window.rootViewController = testee

        for (link, tab) in [
            ("/calendar", "TabBar.calendarTab"),
            ("/conversations", "TabBar.inboxTab"),
            ("/to-do", "TabBar.todoTab"),
            ("/", "TabBar.dashboardTab")
        ] {
            Teacher.router.route(to: link, from: testee)
            XCTAssertEqual(testee.selectedViewController?.tabBarItem.accessibilityIdentifier, tab, link)
        }
        XCTAssertNil(testee.presentedViewController)
    }

    func test_linkInTheApp_whenOnlyTeachersHaveALogin_shouldOpenOnlyTheTabsThatAreThere() {
        useSchool(["pupils": false])
        testee = makeController()
        window.rootViewController = testee

        // WHEN
        Teacher.router.route(to: "/calendar", from: testee)
        // THEN
        XCTAssertEqual(testee.selectedIndex, 1)

        // WHEN there is no tab for the messages
        Teacher.router.route(to: "/conversations", from: testee)
        // THEN
        XCTAssertEqual(testee.selectedIndex, 1)
        XCTAssertNil(testee.presentedViewController)
    }

    // MARK: - Private helpers

    private func makeController() -> TeacherTabBarController {
        let controller = TeacherTabBarController()
        controller.loadViewIfNeeded()
        return controller
    }
}
