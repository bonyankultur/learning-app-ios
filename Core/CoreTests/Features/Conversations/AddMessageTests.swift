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

import Foundation
@testable import Core
import XCTest

class AddMessageTests: CoreTestCase {

    override func setUp() {
        super.setUp()
        Clock.mockNow(Date())
    }

    override func tearDown() {
        Clock.reset()
        super.tearDown()
    }

    func testWrite() {
        let conversation = Conversation.make(from: .make(
            message_count: 1,
            messages: [ .make() ]
        ))
        let useCase = AddMessage(conversationID: "1", body: "See-Gee-IN-YOU!")
        api.mock(useCase, value: .make(
            workflow_state: .read,
            last_message: "See-Gee-IN-YOU!",
            last_message_at: Clock.now,
            participants: [ .make(), .make(id: "2", name: "two") ],
            message_count: 2,
            audience: [ "1", "2" ],
            messages: [ .make(
                id: "2",
                body: "See-Gee-IN-YOU!",
                author_id: "2",
                participating_user_ids: [ "1", "2" ]
            ) ]
        ))

        useCase.fetch()
        XCTAssertEqual(conversation.workflowState, .read)
        XCTAssertEqual(conversation.lastMessage, "See-Gee-IN-YOU!")
        XCTAssertEqual(conversation.lastMessageAt?.isoString(), Clock.now.isoString())
        XCTAssertEqual(conversation.participants.count, 2)
        XCTAssertEqual(conversation.audience.count, 2)
        XCTAssertEqual(conversation.messages.count, 2)
        XCTAssertEqual(conversation.messageCount, 2)
    }

    func test_write_shouldPutTheAnswerIntoTheRowsOfAllFilters() {
        let date = Date.make(year: 2025, month: 9, day: 15)
        let save = { (id: String, scope: InboxMessageScope, date: Date) in
            InboxMessageListItem.save(
                .make(id: id, last_message: "some old text", last_message_at: date, last_authored_message: nil, last_authored_message_at: nil),
                currentUserID: "1", isSent: false, contextFilter: nil, scopeFilter: scope, in: self.databaseClient
            )
        }
        _ = [save("1", .inbox, date), save("1", .unread, date), save("2", .inbox, date)]
        _ = Conversation.make(from: .make(id: "1"))
        let useCase = AddMessage(conversationID: "1", body: "some answer")
        // The last message of the reply can still be the one of the other person
        api.mock(useCase, value: .make(
            id: "1",
            last_message: "some old text",
            last_message_at: date,
            last_authored_message_at: date,
            messages: [.make(id: "2", created_at: date.addingTimeInterval(60), body: "some answer")]
        ))

        useCase.fetch()

        let rows: [InboxMessageListItem] = databaseClient.fetch()
        let own = rows.filter { $0.messageId == "1" && $0.scopeFilter != InboxMessageScope.sent.rawValue }
        XCTAssertEqual(own.map(\.message), ["some answer", "some answer"])
        // Canvas does not move the conversation for its author
        XCTAssertEqual(own.map(\.dateRaw), [date, date])
        XCTAssertEqual(own.map(\.shownDateRaw), [date.addingTimeInterval(60), date.addingTimeInterval(60)])
        XCTAssertEqual(rows.first { $0.scopeFilter == InboxMessageScope.sent.rawValue }?.dateRaw, date.addingTimeInterval(60))
        XCTAssertEqual(rows.filter { $0.messageId == "2" }.map(\.message), ["some old text"])
    }

    func test_didWrite_whenTheRowIsNewer_shouldLeaveIt() {
        let date = Date.make(year: 2025, month: 9, day: 15)
        let row = InboxMessageListItem.make(id: "1", in: databaseClient)
        row.message = "some text"
        row.dateRaw = date

        InboxMessageListItem.didWrite("some answer", at: date.addingTimeInterval(-60), in: "1", client: databaseClient)
        XCTAssertEqual(row.message, "some text")

        InboxMessageListItem.didWrite(String(repeating: "a", count: 101), at: date, in: "1", client: databaseClient)
        XCTAssertEqual(row.message, String(repeating: "a", count: 100) + "…")
    }

    func testUsesLastAuthoredIfLastIsNull() {
        let conversation = Conversation.make()

        let useCase = AddMessage(conversationID: "1", body: "See-Gee-IN-YOU")
        api.mock(useCase, value: APIConversation.make(
            last_message: nil,
            last_message_at: nil,
            last_authored_message: "See-Gee-IN-YOU",
            last_authored_message_at: Clock.now
        ))

        useCase.fetch()
        XCTAssertEqual(conversation.lastMessage, "See-Gee-IN-YOU")
        XCTAssertEqual(conversation.lastMessageAt?.isoString(), Clock.now.isoString())
    }
}
