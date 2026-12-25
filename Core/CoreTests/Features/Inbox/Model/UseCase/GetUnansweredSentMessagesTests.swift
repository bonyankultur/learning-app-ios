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

final class GetUnansweredSentMessagesTests: CoreTestCase {

    private var testee: GetUnansweredSentMessages!

    override func setUp() {
        super.setUp()
        testee = .init(context: nil, currentUserID: currentSession.userID)
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    func test_request_shouldAskForTheNewestSentMessages() {
        XCTAssertEqual(testee.request.scope, .sent)
        XCTAssertEqual(testee.request.perPage, 50)
        XCTAssertEqual(testee.request.filter, nil)

        testee = .init(context: .course("42"), currentUserID: "")
        XCTAssertEqual(testee.request.filter, "course_42")
    }

    func test_write_shouldSaveRowsUnderAllThatCountAsRead() {
        write([makeUnanswered("7", state: .unread)])

        XCTAssertEqual(rowsUnderAll.map(\.messageId), ["7"])
        XCTAssertEqual(rowsUnderAll.first?.state, .read)
        XCTAssertEqual(rowsUnderAll.first?.isUnansweredUnderAll, true)
        XCTAssertEqual(rowsUnderAll.first?.isArchiveActionAvailable, false)
    }

    func test_write_shouldTakeOldRowsAway() {
        write([makeUnanswered("7"), makeUnanswered("8", subject: "subject 8")])

        write([makeUnanswered("8", subject: "subject 8")])

        XCTAssertEqual(rowsUnderAll.map(\.messageId), ["8"])
    }

    func test_refreshOfTheList_shouldKeepTheRows() {
        write([makeUnanswered("7")])
        let list = GetInboxMessageList(currentUserId: currentSession.userID)
        list.write(response: [.make(id: "1")], urlResponse: nil, to: databaseClient)

        // WHEN
        list.reset(context: databaseClient)
        list.write(response: [.make(id: "2")], urlResponse: nil, to: databaseClient)
        // THEN
        XCTAssertEqual(rowsUnderAll.map(\.messageId).sorted(), ["2", "7"])
    }

    func test_answer_shouldMakeItANormalRowAndNotASecondOne() {
        write([makeUnanswered("7")])
        let list = GetInboxMessageList(currentUserId: currentSession.userID)

        // WHEN the server has it in the list now
        list.reset(context: databaseClient)
        list.write(response: [.make(id: "7", workflow_state: .unread)], urlResponse: nil, to: databaseClient)
        // THEN
        XCTAssertEqual(rowsUnderAll.map(\.state), [.unread])
        XCTAssertEqual(rowsUnderAll.first?.isUnansweredUnderAll, false)

        // WHEN an older answer about the sent messages comes after it
        write([makeUnanswered("7")])
        // THEN
        XCTAssertEqual(rowsUnderAll.map(\.state), [.unread])
    }

    // MARK: - After a send

    func test_send_shouldForgetTheAnswersOfEachFilter() {
        for write in [
            { CreateConversation(subject: "", body: "", recipientIDs: []).write(response: [], urlResponse: nil, to: self.databaseClient) },
            { AddMessage(conversationID: "7", body: "").write(response: nil, urlResponse: nil, to: self.databaseClient) }
        ] {
            let others = ["inbox/inbox?contextCode=all", "some key"]
            for key in ["inbox/unanswered?contextCode=all", "inbox/unanswered?contextCode=course_42"] + others {
                let ttl: TTL = databaseClient.insert()
                ttl.key = key
            }

            write()

            let left: [TTL] = databaseClient.fetch()
            XCTAssertEqual(left.map(\.key).sorted(), others)
            databaseClient.delete(left)
        }
    }

    // MARK: - Private helpers

    private var rowsUnderAll: [InboxMessageListItem] {
        databaseClient.fetch(scope: GetInboxMessageList(currentUserId: "").scope)
    }

    private func write(_ response: [APIConversation]) {
        testee.write(response: response, urlResponse: nil, to: databaseClient)
    }

    private func makeUnanswered(
        _ id: String,
        subject: String = "some subject",
        state: ConversationWorkflowState = .read
    ) -> APIConversation {
        .make(id: id, subject: subject, workflow_state: state, last_message: nil, last_message_at: nil)
    }
}
