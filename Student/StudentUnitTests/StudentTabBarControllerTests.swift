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

    // MARK: - Private helpers

    private func makeController() -> StudentTabBarController {
        let controller = StudentTabBarController(isLearnerDashboardEnabledOnInstance: false)
        controller.loadViewIfNeeded()
        return controller
    }

    private func identifiers(of controller: StudentTabBarController) -> [String] {
        controller.viewControllers?.compactMap { $0.tabBarItem.accessibilityIdentifier } ?? []
    }
}
