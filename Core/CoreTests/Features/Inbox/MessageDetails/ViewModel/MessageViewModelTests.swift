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

final class MessageViewModelTests: CoreTestCase {

    private static let testData = (
        early: Date.make(year: 2025, month: 9, day: 15),
        late: Date.make(year: 2025, month: 9, day: 20)
    )
    private lazy var testData = Self.testData

    private var testee: MessageViewModel!
    private var userMap: [String: ConversationParticipant]!

    override func setUp() {
        super.setUp()
        userMap = [
            "7": .make(from: .make(id: "7", name: "name 7")),
            "42": .make(from: .make(id: "42", name: "name 42"))
        ]
    }

    override func tearDown() {
        testee = nil
        userMap = nil
        super.tearDown()
    }

    // MARK: - Forwarded messages

    func test_forwarded_whenMessageForwardsNothing_shouldBeEmpty() {
        testee = makeViewModel(.make(id: "2", author_id: "7"))

        XCTAssertEqual(testee.forwarded.count, 0)
    }

    func test_forwarded_shouldHaveAuthorDateTextAndFilesOldestFirst() {
        testee = makeViewModel(.make(id: "2", author_id: "7", forwarded_messages: [
            .make(id: "4", created_at: testData.late, body: "text 4", author_id: "42"),
            .make(id: "3", created_at: testData.early, body: "text 3", author_id: "7", attachments: [.make(id: "100")])
        ]))

        XCTAssertEqual(testee.forwarded.map(\.body), ["text 3", "text 4"])
        XCTAssertEqual(testee.forwarded.map(\.author), ["name 7", "name 42"])
        XCTAssertEqual(testee.forwarded.map(\.date), [testData.early.relativeDateTimeString, testData.late.relativeDateTimeString])
        XCTAssertEqual(testee.forwarded.first?.attachments.map(\.id), ["100"])
        XCTAssertEqual(testee.forwarded.map(\.showAttachments), [true, false])
    }

    func test_forwarded_whenForwardedMessageForwardsToo_shouldHaveBoth() {
        testee = makeViewModel(.make(id: "2", author_id: "7", forwarded_messages: [
            .make(id: "3", body: "text 3", author_id: "42", forwarded_messages: [
                .make(id: "4", body: "text 4", author_id: "7")
            ])
        ]))

        XCTAssertEqual(testee.forwarded.first?.forwarded.map(\.body), ["text 4"])
        XCTAssertEqual(testee.forwarded.first?.forwarded.map(\.author), ["name 7"])
    }

    func test_forwarded_whenMessageIsForwardedTwoTimes_shouldStayInBoth() {
        let first = makeMessage(.make(id: "2", forwarded_messages: [.make(id: "4")]))
        let second = makeMessage(.make(id: "3", forwarded_messages: [.make(id: "4")]))

        XCTAssertEqual(first.forwarded.map(\.id), ["4"])
        XCTAssertEqual(second.forwarded.map(\.id), ["4"])
    }

    // MARK: - Private helpers

    private func makeMessage(_ message: APIConversationMessage) -> ConversationMessage {
        .make(from: message, in: databaseClient)
    }

    private func makeViewModel(_ message: APIConversationMessage) -> MessageViewModel {
        .init(item: makeMessage(message), myID: "1", userMap: userMap, router: router)
    }
}
