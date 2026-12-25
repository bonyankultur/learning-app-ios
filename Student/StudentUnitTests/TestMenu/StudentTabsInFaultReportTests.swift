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

#if TEST_MENU

@testable import Core
@testable import Student
import TestsFoundation
import XCTest

final class StudentTabsInFaultReportTests: StudentTestCase {

    private var testee: StudentTabBarController!

    override func setUp() {
        super.setUp()
        testee = .init(isLearnerDashboardEnabledOnInstance: false)
        testee.loadViewIfNeeded()
    }

    override func tearDown() {
        testee = nil
        FaultLog.shared.clear()
        super.tearDown()
    }

    func test_tabs_shouldHaveTheirOwnAddresses() {
        XCTAssertEqual(
            testee.viewControllers?.map { $0.faultLogTab?.route },
            ["/", "/calendar", "/to-do", "/notifications", "/conversations"]
        )
        XCTAssertEqual(
            testee.viewControllers?.map { $0.faultLogTab?.name },
            testee.tabBar.items?.map(\.title)
        )
    }

    func test_changeOfTab_shouldStandInTheListOfPages() {
        for tab in testee.viewControllers?.dropFirst() ?? [] {
            FaultLog.shared.clear()

            _ = testee.tabBarController(testee, shouldSelect: tab)

            let route = tab.faultLogTab?.route ?? "no address"
            let name = tab.faultLogTab?.name ?? "no name"
            XCTAssertEqual(FaultLog.shared.pages.first?.hasSuffix(" \(name) (\(route))"), true, route)
        }
    }
}

#endif
