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

class GetInboxMessageListTests: CoreTestCase {

    // MARK: - Cache Invalidation

    func testInvalidateCaches() {
        // MARK: - GIVEN
        let cacheKeys = [
            "inbox/all?contextCode=course_20783",
            "inbox/all?contextCode=course_23500",
            "inbox/all?contextCode=course_23498",
            "inbox/all?contextCode=course_21978",
            "inbox/sent?contextCode=course_23500",
            "inbox/unread?contextCode=course_23498",
            "inbox/all?contextCode=all",
            "inbox/starred?contextCode=all",
            "inbox/unread?contextCode=all",
            "inbox/archived?contextCode=all",
            "imbox/archived?contextCode=all"
        ]
        var ttls: [TTL] = []

        for key in cacheKeys {
            let ttl: TTL = databaseClient.insert()
            ttl.key = key
            ttl.lastRefresh = .distantFuture
            ttls.append(ttl)
        }

        XCTAssertEqual(databaseClient.registeredObjects.count, 11)
        let testee = GetInboxMessageList(currentUserId: "")

        // MARK: - WHEN
        testee.invalidateCaches(in: databaseClient)

        // MARK: - THEN
        XCTAssertEqual(databaseClient.registeredObjects.count, 1)
        guard let ttl = databaseClient.registeredObjects.first as? TTL else { return XCTFail() }
        XCTAssertEqual(ttl.key, "imbox/archived?contextCode=all")
        XCTAssertEqual(ttl.lastRefresh, .distantFuture)
    }

    func test_cacheKey_shouldNotBeTheOneOfTheOlderOrder() {
        let testee = GetInboxMessageList(currentUserId: "1")
        let old: TTL = databaseClient.insert()
        old.key = "inbox/inbox?contextCode=all"
        old.lastRefresh = Clock.now

        // WHEN the app has got an update
        XCTAssertEqual(testee.hasExpired(in: databaseClient), true)

        // WHEN the list has loaded since
        testee.updateTTL(in: databaseClient)
        XCTAssertEqual(testee.hasExpired(in: databaseClient), false)
    }

    // MARK: - Date of an own answer

    private static let theirDate = Date.make(year: 2025, month: 9, day: 15)
    private static let ownDate = Date.make(year: 2025, month: 9, day: 17)

    /// Canvas gives no date for it if somebody else began the conversation.
    func test_write_whenTheOtherBegan_shouldShowTheDateOfTheOwnAnswerAndKeepThePlace() {
        makeTalk(own: [("some first answer", Date.make(year: 2025, month: 9, day: 16)), ("some answer", Self.ownDate)])

        let row = write(lastMessage: "some answer")

        XCTAssertEqual(row?.shownDateRaw, Self.ownDate)
        XCTAssertEqual(row?.dateRaw, Self.theirDate)
        XCTAssertEqual(row?.message, "some answer")
    }

    func test_write_whenTheAnswerIsLong_shouldKnowItByItsBeginning() {
        // Two signs for a person, and more for Canvas
        let text = "👩‍👧 é " + String(repeating: "a", count: 200)
        makeTalk(own: [(text, Self.ownDate)])
        let shown = String(String.UnicodeScalarView(text.unicodeScalars.prefix(97))) + "..."

        XCTAssertEqual(write(lastMessage: shown)?.shownDateRaw, Self.ownDate)
    }

    func test_write_whenTheOtherHasWrittenSince_shouldShowTheirDate() {
        makeTalk(own: [("some answer", Date.make(year: 2025, month: 9, day: 14))])

        XCTAssertEqual(write(lastMessage: "some answer")?.shownDateRaw, Self.theirDate)
    }

    func test_write_whenTheOwnAnswerWasDeletedOnAnotherDevice_shouldShowTheirDate() {
        makeTalk(own: [("some answer", Self.ownDate)])

        XCTAssertEqual(write(lastMessage: "some text")?.shownDateRaw, Self.theirDate)
        XCTAssertEqual(write(lastMessage: "some...")?.shownDateRaw, Self.theirDate)
        XCTAssertEqual(write(lastMessage: nil)?.shownDateRaw, Self.theirDate)
    }

    func test_write_whenThePersonBegan_shouldShowTheDateOfTheServer() {
        makeTalk(own: [("some answer", Self.ownDate)])
        let date = Date.make(year: 2025, month: 9, day: 18)

        XCTAssertEqual(write(lastMessage: "some answer", lastAuthoredAt: date)?.shownDateRaw, date)
    }

    /// After a logout, somebody else can open the same conversation on this phone.
    func test_write_whenAnotherPersonHasWrittenIt_shouldShowTheDateOfTheServer() {
        makeTalk(own: [("some answer", Self.ownDate)])

        XCTAssertEqual(write(lastMessage: "some answer", currentUserID: "8")?.shownDateRaw, Self.theirDate)
    }

    func test_write_whenThePhoneDoesNotHaveTheConversation_shouldShowTheDateOfTheServer() {
        XCTAssertEqual(write(lastMessage: "some answer")?.shownDateRaw, Self.theirDate)
    }

    // MARK: - Private helpers

    /// Somebody else has begun it, and the person with the number 7 has answered.
    private func makeTalk(own: [(text: String, date: Date)]) {
        let theirs = APIConversationMessage.make(id: "100", created_at: Self.theirDate, body: "some text", author_id: "9")
        let answers = own.enumerated().map { APIConversationMessage.make(id: "\($0.offset + 101)", created_at: $0.element.date, body: $0.element.text, author_id: "7") }
        Conversation.save(.make(id: "42", messages: answers.reversed() + [theirs]), in: databaseClient)
    }

    private func write(lastMessage: String?, lastAuthoredAt: Date? = nil, currentUserID: String = "7") -> InboxMessageListItem? {
        GetInboxMessageList(currentUserId: currentUserID).write(
            response: [.make(
                id: "42",
                last_message: lastMessage,
                last_message_at: Self.theirDate,
                last_authored_message: lastAuthoredAt == nil ? nil : lastMessage,
                last_authored_message_at: lastAuthoredAt
            )],
            urlResponse: nil,
            to: databaseClient
        )
        let rows: [InboxMessageListItem] = databaseClient.fetch()
        XCTAssertEqual(rows.count, 1)
        return rows.first
    }
}
