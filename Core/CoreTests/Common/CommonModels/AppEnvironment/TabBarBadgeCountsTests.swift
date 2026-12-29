//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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

import XCTest
@testable import Core
import TestsFoundation

class TabBarBadgeCountsTests: CoreTestCase {
    let messageItem = UITabBarItem()
    let todoItem = UITabBarItem()

    func testUpdatesExistingNotificationCountWhenNotificationCenterUpdated() {
        // GIVEN
        TabBarBadgeCounts.messageItem = messageItem
        TabBarBadgeCounts.todoItem = todoItem
        TabBarBadgeCounts.unreadMessageCount = 7
        TabBarBadgeCounts.todoListCount = 2

        // WHEN
        TabBarBadgeCounts.notificationCenter = notificationCenter

        // THEN
        XCTAssertEqual(notificationCenter.badgeCount, 9)
        XCTAssertEqual(messageItem.badgeValue, "7")
        XCTAssertEqual(todoItem.badgeValue, "2")
    }

    func testUpdatesNotificationCountOnExistingNotificationCenter() {
        // GIVEN
        TabBarBadgeCounts.notificationCenter = notificationCenter
        TabBarBadgeCounts.messageItem = messageItem
        TabBarBadgeCounts.todoItem = todoItem

        // WHEN
        TabBarBadgeCounts.unreadMessageCount = 7
        TabBarBadgeCounts.todoListCount = 2

        // THEN
        XCTAssertEqual(notificationCenter.badgeCount, 9)
        XCTAssertEqual(messageItem.badgeValue, "7")
        XCTAssertEqual(todoItem.badgeValue, "2")
    }

    // MARK: - Another person

    func test_numbers_whenThePersonChanges_shouldAllBeZero() {
        TabBarBadgeCounts.notificationCenter = notificationCenter
        environment.userDidLogin(session: currentSession)
        setAllNumbers()
        XCTAssertEqual(notificationCenter.badgeCount, 14)

        // WHEN the same person gets a new token
        environment.currentSession = currentSession.refresh(accessToken: "some new token", expiresAt: nil)
        // THEN
        XCTAssertEqual(notificationCenter.badgeCount, 14)

        // WHEN another account works in the background
        environment.userDidLogin(session: .make(userID: "7"), isSilent: true)
        // THEN
        XCTAssertEqual(notificationCenter.badgeCount, 14)

        // WHEN another person opens the app
        environment.userDidLogin(session: .make(userID: "42"))
        // THEN
        assertAllNumbersAreZero()
    }

    func test_numbers_whenThePersonLeaves_shouldAllBeZero() {
        TabBarBadgeCounts.notificationCenter = notificationCenter

        // WHEN the start page opens
        environment.userDidLogin(session: currentSession)
        setAllNumbers()
        environment.widgetUserDidLogout()
        // THEN
        assertAllNumbersAreZero()

        // WHEN the person logs out
        environment.userDidLogin(session: currentSession)
        setAllNumbers()
        environment.userDidLogout(session: currentSession)
        // THEN
        assertAllNumbersAreZero()
    }

    private func setAllNumbers() {
        TabBarBadgeCounts.unreadMessageCount = 7
        TabBarBadgeCounts.todoListCount = 2
        TabBarBadgeCounts.unreadActivityStreamCount = 5
    }

    private func assertAllNumbersAreZero(line: UInt = #line) {
        XCTAssertEqual(TabBarBadgeCounts.unreadMessageCount, 0, line: line)
        XCTAssertEqual(TabBarBadgeCounts.todoListCount, 0, line: line)
        XCTAssertEqual(TabBarBadgeCounts.unreadActivityStreamCount, 0, line: line)
        XCTAssertEqual(notificationCenter.badgeCount, 0, line: line)
    }

    func testResetsNotificationCounts() {
        // GIVEN
        TabBarBadgeCounts.notificationCenter = notificationCenter
        TabBarBadgeCounts.messageItem = messageItem
        TabBarBadgeCounts.todoItem = todoItem
        TabBarBadgeCounts.unreadMessageCount = 7
        TabBarBadgeCounts.todoListCount = 2

        // WHEN
        TabBarBadgeCounts.unreadMessageCount = 0
        TabBarBadgeCounts.todoListCount = 0

        // THEN
        XCTAssertEqual(notificationCenter.badgeCount, 0)
        XCTAssertEqual(messageItem.badgeValue, nil)
        XCTAssertEqual(todoItem.badgeValue, nil)
    }
}
