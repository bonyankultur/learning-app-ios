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
import TestsFoundation
import XCTest

class InboxMessageListItemTests: CoreTestCase {

    func testState() {
        let testee: InboxMessageListItem = databaseClient.insert()

        testee.stateRaw = "read"
        XCTAssertEqual(testee.state, .read)

        testee.stateRaw = "unread"
        XCTAssertEqual(testee.state, .unread)

        testee.stateRaw = "archived"
        XCTAssertEqual(testee.state, .archived)

        testee.stateRaw = "randomjunk"
        XCTAssertEqual(testee.state, .unread)
    }

    func testIsMarkAsReadActionAvaiable() {
        let testee: InboxMessageListItem = databaseClient.insert()

        testee.stateRaw = "read"
        XCTAssertEqual(testee.isMarkAsReadActionAvailable, false)

        testee.stateRaw = "unread"
        XCTAssertEqual(testee.isMarkAsReadActionAvailable, true)

        testee.stateRaw = "archived"
        XCTAssertEqual(testee.isMarkAsReadActionAvailable, true)
    }

    func testIsArchiveActionAvailable() {
        let testee: InboxMessageListItem = databaseClient.insert()

        testee.stateRaw = "read"
        XCTAssertEqual(testee.isArchiveActionAvailable, true)

        testee.stateRaw = "unread"
        XCTAssertEqual(testee.isArchiveActionAvailable, true)

        testee.stateRaw = "archived"
        XCTAssertEqual(testee.isArchiveActionAvailable, false)
    }

    func testDate() {
        let testee: InboxMessageListItem = databaseClient.insert()
        testee.dateRaw = Date(timeIntervalSince1970: 42)
        XCTAssertEqual(testee.date, Date(timeIntervalSince1970: 42).relativeDateOnlyString)
    }

    func testAvatar() {
        let testee: InboxMessageListItem = databaseClient.insert()

        testee.avatarNameRaw = nil
        testee.avatarURLRaw = nil
        XCTAssertEqual(testee.avatar, .group)

        testee.avatarNameRaw = nil
        testee.avatarURLRaw = .make()
        XCTAssertEqual(testee.avatar, .group)

        testee.avatarNameRaw = "testName"
        testee.avatarURLRaw = nil
        XCTAssertEqual(testee.avatar, .individual(name: "testName",
                                                  profileImageURL: nil))

        testee.avatarNameRaw = "testName"
        testee.avatarURLRaw = .make()
        XCTAssertEqual(testee.avatar, .individual(name: "testName",
                                                  profileImageURL: .make()))
    }

    // MARK: - Newest message

    func test_save_whenSomebodyHasAnswered_shouldShowTheAnswerButNotUnderSent() {
        let ownDate = Date.make(year: 2025, month: 9, day: 1)
        let answerDate = Date.make(year: 2025, month: 9, day: 22)
        let conversation = APIConversation.make(
            last_message: "some answer",
            last_message_at: answerDate,
            last_authored_message: "own text",
            last_authored_message_at: ownDate
        )

        for scope in [InboxMessageScope.inbox, .unread, .starred, .archived] {
            let testee = save(conversation, scope: scope)
            XCTAssertEqual(testee.message, "some answer")
            XCTAssertEqual(testee.dateRaw, answerDate)
        }

        let testee = save(conversation, scope: .sent)
        XCTAssertEqual(testee.message, "own text")
        XCTAssertEqual(testee.dateRaw, ownDate)
    }

    func test_save_whenThePersonHasAnsweredLast_shouldStandWhereCanvasHasIt() {
        let ownDate = Date.make(year: 2025, month: 9, day: 22)
        let placeInCanvas = Date.make(year: 2025, month: 9, day: 1)

        let testee = save(
            .make(
                last_message: "newest text",
                last_message_at: placeInCanvas,
                last_authored_message: "own text",
                last_authored_message_at: ownDate
            ),
            scope: .inbox
        )

        XCTAssertEqual(testee.message, "newest text")
        XCTAssertEqual(testee.dateRaw, placeInCanvas)
        XCTAssertEqual(testee.date, ownDate.relativeDateOnlyString)
    }

    func test_save_whenOneOfTheTwoIsMissing_shouldTakeTheOther() {
        let date = Date.make(year: 2025, month: 9, day: 15)

        // WHEN nobody has answered
        var testee = save(
            .make(last_message: nil, last_message_at: nil, last_authored_message: "own text", last_authored_message_at: date),
            scope: .inbox
        )
        // THEN
        XCTAssertEqual(testee.message, "own text")
        XCTAssertEqual(testee.dateRaw, date)

        // WHEN the person has not written anything
        testee = save(
            .make(last_message: "some message", last_message_at: date, last_authored_message: nil, last_authored_message_at: nil),
            scope: .sent
        )
        // THEN
        XCTAssertEqual(testee.message, "some message")
        XCTAssertEqual(testee.dateRaw, date)
    }

    private func save(_ conversation: APIConversation, scope: InboxMessageScope) -> InboxMessageListItem {
        InboxMessageListItem.save(
            conversation,
            currentUserID: "7",
            isSent: scope == .sent,
            contextFilter: nil,
            scopeFilter: scope,
            in: databaseClient
        )
    }
}
