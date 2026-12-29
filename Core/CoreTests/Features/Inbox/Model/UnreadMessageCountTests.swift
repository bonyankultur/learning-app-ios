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

final class UnreadMessageCountTests: CoreTestCase {

    private var testee: UnreadMessageCount!
    private var countOnServer: UInt!
    private var askCount: Int!

    override func setUp() {
        super.setUp()
        TabBarBadgeCounts.unreadMessageCount = 100
        countOnServer = 42
        askCount = 0
        testee = .init()
        api.mock(GetConversationsUnreadCountRequest()) { [weak self] _ in
            self?.askCount += 1
            let count: UInt? = self?.countOnServer
            return (count.map { GetConversationsUnreadCountRequest.Response(unread_count: $0) }, nil, nil)
        }
    }

    override func tearDown() {
        testee = nil
        countOnServer = nil
        askCount = nil
        TabBarBadgeCounts.unreadMessageCount = 0
        super.tearDown()
    }

    func test_ask_shouldShowTheNumberOfTheServer() {
        testee.ask(env: environment)

        waitUntil(5, shouldFail: true) { TabBarBadgeCounts.unreadMessageCount == 42 }
        XCTAssertEqual(TabBarBadgeCounts.unreadMessages.value, 42)
    }

    func test_ask_whenThereIsNoAnswer_shouldCountTheSavedRowsOfTheListWithoutAFilter() {
        countOnServer = nil
        makeRow("1", state: .unread)
        makeRow("2", state: .read)
        makeRow("3", state: .unread, scope: .starred)
        makeRow("4", state: .unread, contextFilter: "course_7")

        testee.ask(env: environment)

        waitUntil(5, shouldFail: true) { askCount == 1 }
        XCTAssertEqual(TabBarBadgeCounts.unreadMessageCount, 1)
    }

    func test_ask_whenTheServerDoesNotAnswerLater_shouldKeepTheNumber() {
        testee.ask(env: environment)
        waitUntil(5, shouldFail: true) { TabBarBadgeCounts.unreadMessageCount == 42 }

        countOnServer = nil
        testee.ask(env: environment)

        waitUntil(5, shouldFail: true) { askCount == 2 }
        drainMainQueue()
        XCTAssertEqual(TabBarBadgeCounts.unreadMessageCount, 42)
    }

    func test_count_whenTheAppComesBack_shouldBeAskedFor() {
        testee.ask(env: environment)
        waitUntil(5, shouldFail: true) { TabBarBadgeCounts.unreadMessageCount == 42 }

        countOnServer = 7
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)

        waitUntil(5, shouldFail: true) { TabBarBadgeCounts.unreadMessageCount == 7 }
    }

    func test_changeWillGoOut_shouldLetNoOlderAnswerPutTheNumberBack() {
        testee.ask(env: environment)
        waitUntil(5, shouldFail: true) { TabBarBadgeCounts.unreadMessageCount == 42 }

        // WHEN the person reads one, and something asks before the server knows it
        let didArrive = testee.changeWillGoOut(env: environment)
        TabBarBadgeCounts.unreadMessageCount = 41
        testee.ask(env: environment)
        waitUntil(5, shouldFail: true) { askCount == 2 }
        drainMainQueue()
        // THEN
        XCTAssertEqual(TabBarBadgeCounts.unreadMessageCount, 41)

        // WHEN the server has it
        countOnServer = 7
        didArrive()
        // THEN
        waitUntil(5, shouldFail: true) { TabBarBadgeCounts.unreadMessageCount == 7 }
    }

    func test_changeWillGoOut_whenItNeverEnds_shouldNotStopTheNumberForEver() {
        Clock.mockNow(Date())
        _ = testee.changeWillGoOut(env: environment)

        Clock.mockNow(Clock.now.addingTimeInterval(61))
        testee.ask(env: environment)

        waitUntil(5, shouldFail: true) { TabBarBadgeCounts.unreadMessageCount == 42 }
    }

    func test_ask_whenAnotherAccountWorksInTheBackground_shouldNotAsk() {
        environment.userDidLogin(session: currentSession)
        environment.userDidLogin(session: .make(userID: "some other id"), isSilent: true)

        testee.ask(env: environment)

        drainMainQueue()
        XCTAssertEqual(askCount, 0)
        XCTAssertEqual(TabBarBadgeCounts.unreadMessageCount, 100)
    }

    // MARK: - Private helpers

    private func makeRow(_ id: String, state: ConversationWorkflowState, scope: InboxMessageScope = .inbox, contextFilter: String? = nil) {
        let row = InboxMessageListItem.make(id: id, in: databaseClient)
        row.state = state
        row.scopeFilter = scope.rawValue
        row.contextFilter = contextFilter
    }
}
