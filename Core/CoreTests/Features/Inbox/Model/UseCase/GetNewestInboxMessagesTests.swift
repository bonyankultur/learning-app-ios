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
import CoreData
import TestsFoundation
import XCTest

final class GetNewestInboxMessagesTests: CoreTestCase {

    private static let testData = (
        now: Date.make(year: 2025, month: 9, day: 15, hour: 12),
        firstPage: (1...20).map { "\($0)" }
    )
    private lazy var testData = Self.testData

    private var list: GetInboxMessageList!
    private var testee: GetNewestInboxMessages!

    override func setUp() {
        super.setUp()
        Clock.mockNow(testData.now)
        ConversationNews.shared.forget(currentSession)
        list = .init(currentUserId: "1")
        testee = .init(list: list) { $0(true) }
    }

    override func tearDown() {
        ConversationNews.shared.forget(currentSession)
        Clock.reset()
        list = nil
        testee = nil
        super.tearDown()
    }

    // MARK: - Write

    func test_write_shouldBringTheNewestRowsAndKeepTheOlderOnes() {
        write(testData.firstPage)
        makeRow("older", minutesAgo: 5000)

        // WHEN somebody writes in the conversation of the 20th row, and somebody else starts a new one
        testee.write(response: answer(["new", "20"] + testData.firstPage.prefix(18), minutesAgo: ["new": 1, "20": 2]), urlResponse: nil, to: databaseClient)

        // THEN
        XCTAssertEqual(rowIDs, ["new", "20"] + testData.firstPage.prefix(19) + ["older"])
        XCTAssertEqual(testee.hasGap, false)
    }

    func test_write_whenThePersonHasAnsweredInAnOldTalk_shouldKeepItsRow() {
        write(testData.firstPage)
        makeRow("older", minutesAgo: 5000)
        // Canvas does not move it up for the author, so it is not among the 20 of the answer
        InboxMessageListItem.didWrite("some own answer", at: testData.now.addingTimeInterval(-90), in: "older", client: databaseClient)

        testee.write(response: answer(["new"] + testData.firstPage.prefix(19), minutesAgo: ["new": 1]), urlResponse: nil, to: databaseClient)

        XCTAssertEqual(rowIDs, ["new"] + testData.firstPage + ["older"])
        XCTAssertEqual(rows.last?.message, "some own answer")
    }

    func test_write_whenTheAnswerHasAllRows_shouldTakeAwayAllOthers() {
        makeRow("1", minutesAgo: 10)
        makeRow("older", minutesAgo: 5000)

        testee.write(response: answer(["1"]), urlResponse: nil, to: databaseClient)

        XCTAssertEqual(rowIDs, ["1"])
    }

    func test_write_whenMoreThanOnePageIsNew_shouldLeaveTheListAlone() {
        makeRow("older", minutesAgo: 5000)

        testee.write(response: answer(testData.firstPage), urlResponse: nil, to: databaseClient)

        XCTAssertEqual(testee.hasGap, true)
        XCTAssertEqual(rowIDs, ["older"])
    }

    func test_write_whenTheOnlyKnownTalkComesFromFarBelow_shouldFindTheGap() {
        makeRow("older", minutesAgo: 5000)
        makeRow("oldest", minutesAgo: 6000)
        let otherNewOnes = Array(testData.firstPage.prefix(19))

        // WHEN somebody has written in it
        testee.write(response: answer(["older"] + otherNewOnes, minutesAgo: ["older": 1]), urlResponse: nil, to: databaseClient)
        // THEN
        XCTAssertEqual(testee.hasGap, true)
        XCTAssertEqual(rowIDs, ["older", "oldest"])

        // WHEN nothing has changed in it
        testee.write(response: answer(otherNewOnes + ["older"], minutesAgo: ["older": 5000]), urlResponse: nil, to: databaseClient)
        // THEN
        XCTAssertEqual(testee.hasGap, false)
        XCTAssertEqual(rowIDs, otherNewOnes + ["older", "oldest"])
    }

    func test_write_whenAnOwnAnswerHasArrivedInTheMeantime_shouldKeepItsText() {
        makeRow("1", minutesAgo: 10)
        makeRow("2", minutesAgo: 20)

        fetch(answer(["1", "2"])) { [self] in
            InboxMessageListItem.didWrite("some own answer", at: testData.now, in: "2", of: currentSession.uniqueID, client: databaseClient)
        }
        // THEN
        XCTAssertEqual(rowIDs, ["1", "2"])
        XCTAssertEqual(rows.last?.message, "some own answer")

        // WHEN the list asks again, the server knows it
        fetch(answer(["1", "2"])) {}
        // THEN
        XCTAssertEqual(rows.last?.message, "some text")
    }

    func test_fetch_whenTheTalkWasReadInTheMeantime_shouldStayRead() {
        makeRow("1", minutesAgo: 10)
        makeRow("2", minutesAgo: 20)

        // WHEN the open talk gets its answer between the question and the answer for the list
        fetch(answer(["1", "2"])) { [self] in
            GetConversation(id: "1").write(response: makeRead("1"), urlResponse: nil, to: databaseClient)
        }
        // THEN
        XCTAssertEqual(rows.map(\.state), [.read, .unread])

        // WHEN somebody writes after that, and the list asks again
        fetch(answer(["1", "2"])) {}
        // THEN
        XCTAssertEqual(rows.map(\.state), [.unread, .unread])
    }

    func test_fetch_whenTheTalkWasArchivedInTheMeantime_shouldNotBringItBack() {
        makeRow("2", minutesAgo: 20)
        var didArrive: ((Bool) -> Void)?

        // WHEN the server does not have the change yet
        didArrive = ConversationNews.shared.stateWillChange(to: .archived, in: "1", of: currentSession)
        fetch(answer(["1", "2"])) {}
        // THEN
        XCTAssertEqual(rowIDs, ["2"])

        // WHEN the change fails
        didArrive?(false)
        fetch(answer(["1", "2"])) {}
        // THEN
        XCTAssertEqual(rowIDs, ["1", "2"])
    }

    func test_fetch_whenSomebodyHasWrittenAfterTheOwnAnswer_shouldShowTheirText() {
        makeRow("1", minutesAgo: 10)
        let ownDate = testData.now.addingTimeInterval(-30)
        let newest = APIConversation.make(
            id: "1",
            last_message: "some newer text of theirs",
            last_message_at: testData.now.addingTimeInterval(-10),
            last_authored_message: "some own answer",
            last_authored_message_at: ownDate
        )

        // WHEN the question is older than both, and the answer of the server knows both
        fetch([newest]) { [self] in
            InboxMessageListItem.didWrite("some own answer", at: ownDate, in: "1", of: currentSession.uniqueID, client: databaseClient)
        }

        XCTAssertEqual(rows.map(\.message), ["some newer text of theirs"])
    }

    func test_write_shouldKeepASentMessageWithoutAnAnswer() {
        makeRow("sent", minutesAgo: 15).isSent = true

        testee.write(response: answer(["1", "2"]), urlResponse: nil, to: databaseClient)

        XCTAssertEqual(Set(rowIDs), ["1", "2", "sent"])
    }

    // MARK: - Fetch

    func test_fetch_shouldWaitUntilTheFingerIsGone() {
        api.mock(list, value: answer(["1"]))
        var fingerIsGone: ((Bool) -> Void)?
        testee = .init(list: list) { fingerIsGone = $0 }
        var hasEnded = false

        // WHEN
        testee.fetch(environment: environment, force: true) { _, _, _ in hasEnded = true }
        waitUntil(5, shouldFail: true) { fingerIsGone != nil }
        // THEN
        XCTAssertEqual(rowIDs, [])

        // WHEN
        fingerIsGone?(true)
        // THEN
        waitUntil(5, shouldFail: true) { hasEnded }
        XCTAssertEqual(rowIDs, ["1"])
    }

    func test_fetch_whenThePersonHasGoneToOlderRows_shouldNotMoveThem() {
        api.mock(list, value: answer(["1"]))
        testee = .init(list: list) { $0(false) }
        var receivedError: Error?

        testee.fetch(environment: environment, force: true) { _, _, error in receivedError = error }

        waitUntil(5, shouldFail: true) { receivedError != nil }
        XCTAssertEqual(rowIDs, [])
    }

    // MARK: - Private helpers

    private var rows: [InboxMessageListItem] { databaseClient.fetch(scope: list.scope) }
    private var rowIDs: [String] { rows.map(\.messageId) }

    /// - parameters:
    ///   - meanwhile: Happens after the answer of the server, and before the list writes it.
    private func fetch(_ answer: [APIConversation], meanwhile: @escaping () -> Void) {
        api.mock(list, value: answer)
        testee = .init(list: list) { mayWrite in
            meanwhile()
            mayWrite(true)
        }
        var hasEnded = false
        testee.fetch(environment: environment, force: true) { _, _, _ in hasEnded = true }
        waitUntil(5, shouldFail: true) { hasEnded }
        drainMainQueue()
    }

    private func makeRead(_ id: String) -> APIConversation {
        var conversation = APIConversation.make(id: id, workflow_state: .read)
        conversation.question = .init(of: currentSession)
        return conversation
    }

    private func write(_ ids: [String]) {
        list.write(response: answer(ids), urlResponse: nil, to: databaseClient)
    }

    /// - parameters:
    ///   - minutesAgo: Without it, the number of the conversation says how old it is.
    private func answer(_ ids: [String], minutesAgo: [String: Int] = [:]) -> [APIConversation] {
        ids.map { id in
            let minutes = minutesAgo[id] ?? (Int(id) ?? 100) * 10
            return .make(
                id: id,
                last_message: "some text",
                last_message_at: testData.now.addingTimeInterval(-60 * Double(minutes)),
                last_authored_message_at: nil
            )
        }
    }

    @discardableResult
    private func makeRow(_ id: String, minutesAgo: Int) -> InboxMessageListItem {
        let row = InboxMessageListItem.make(id: id, in: databaseClient)
        row.dateRaw = testData.now.addingTimeInterval(-60 * Double(minutesAgo))
        row.scopeFilter = InboxMessageScope.inbox.rawValue
        return row
    }
}
