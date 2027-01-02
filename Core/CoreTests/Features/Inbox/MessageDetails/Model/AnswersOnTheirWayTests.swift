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

import Combine
@testable import Core
import TestsFoundation
import XCTest

final class AnswersOnTheirWayTests: CoreTestCase {

    private static let testData = (
        conversationID: "42",
        text: "some answer",
        recipient: Recipient(id: "2", name: "name 2", avatarURL: nil)
    )
    private lazy var testData = Self.testData

    private var testee: AnswersOnTheirWay!
    private var store: MessageDraftStore!
    private var conversationID: CurrentValueSubject<String?, Never>!
    private var messages: CurrentValueSubject<[ConversationMessage], Never>!
    private var refreshes: [PassthroughSubject<Void, Never>] = []
    private var root: URL { workingDirectory.appendingPathComponent("AnswersOnTheirWayTests", isDirectory: true) }

    override func setUp() {
        super.setUp()
        store = .init(place: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
        conversationID = .init(testData.conversationID)
        messages = .init([])
        refreshes = []
    }

    override func tearDown() {
        testee = nil
        try? FileManager.default.removeItem(at: root)
        store = nil
        conversationID = nil
        messages = nil
        refreshes = []
        super.tearDown()
    }

    // MARK: - Rows

    func test_rows_shouldBeTheAnswersOfThisConversation() throws {
        try save("1")
        try save("2", conversationID: "43")
        try save("3", kind: .forward)
        try save("4", hasOnlyLeftOutFiles: true)
        // The person has not pressed the button to send
        try save("5", isSent: false)

        open()

        XCTAssertEqual(testee.rows.value.map(\.id), ["1"])
        XCTAssertEqual(testee.rows.value.first?.text, testData.text)
        XCTAssertEqual(testee.rows.value.first?.recipients, [testData.recipient])
    }

    func test_rows_whenTheConversationIsNotLoadedYet_shouldComeLater() throws {
        try save("1")
        conversationID.send(nil)
        open()
        XCTAssertEqual(testee.rows.value, [])

        conversationID.send(testData.conversationID)

        XCTAssertEqual(testee.rows.value.map(\.id), ["1"])
    }

    func test_state_shouldSayWhatTheListSays() throws {
        // WHEN the message can still arrive
        try save("1", secondsAgo: 90)
        open()
        // THEN
        XCTAssertEqual(testee.rows.value.first?.state, .waiting)
        XCTAssertEqual(testee.rows.value.first?.canOpen, false)
        XCTAssertEqual(testee.rows.value.first?.linkText, nil)

        // WHEN it is no longer expected
        try save("1", secondsAgo: 601)
        open()
        // THEN
        XCTAssertEqual(testee.rows.value.first?.state, .maybeSent)
        XCTAssertEqual(testee.rows.value.first?.canOpen, true)
        XCTAssertEqual(testee.rows.value.first?.linkText, "Open")

        // WHEN the server has said no
        try save("1", isRefused: true)
        open()
        // THEN
        XCTAssertEqual(testee.rows.value.first?.state, .notSent)
        XCTAssertEqual(testee.rows.value.first?.canOpen, true)
        XCTAssertEqual(testee.rows.value.first?.linkText, "Retry")
        XCTAssertEqual(testee.rows.value.first?.text, testData.text)
    }

    // MARK: - The end of the way

    func test_rows_whenTheMessageHasArrived_shouldWaitForTheRealOne() throws {
        try save("1")
        open()

        // WHEN the app has found the message on the server
        store.remove("1", of: currentSession)
        waitUntil(5) { refreshes.count == 1 }
        // THEN the row stays, or the answer would be nowhere for a moment
        XCTAssertEqual(testee.rows.value.map(\.id), ["1"])

        // WHEN the conversation is loaded again
        messages.send([makeMessage()])
        refreshes.first?.send()
        waitUntil(5) { testee.rows.value.isEmpty }
        // THEN
        XCTAssertEqual(testee.rows.value, [])
        XCTAssertEqual(refreshes.count, 1)
    }

    func test_rows_whenTheAnswerOfTheSendBringsTheMessage_shouldNotLoad() throws {
        try save("1")
        open()

        store.remove("1", of: currentSession)
        drainMainQueue()
        XCTAssertEqual(testee.rows.value.map(\.id), ["1"])
        messages.send([makeMessage()])

        XCTAssertEqual(testee.rows.value, [])
        waitUntil(1) { !refreshes.isEmpty }
        XCTAssertEqual(refreshes.count, 0)
    }

    func test_rows_whenAnotherAnswerArrivesDuringTheLoad_shouldLoadOnceMore() throws {
        try save("1", secondsAgo: 90)
        try save("2", secondsAgo: 60)
        open()
        store.remove("1", of: currentSession)
        waitUntil(5) { refreshes.count == 1 }

        // WHEN the second one arrives before the answer that has only the first
        store.remove("2", of: currentSession)
        drainMainQueue()
        XCTAssertEqual(refreshes.count, 1)
        messages.send([makeMessage(secondsAgo: 89)])
        refreshes.first?.send()
        waitUntil(5) { refreshes.count == 2 }
        // THEN it still has its row
        XCTAssertEqual(testee.rows.value.map(\.id), ["2"])

        messages.send([makeMessage(secondsAgo: 89), makeMessage(secondsAgo: 59)])
        refreshes.last?.send()
        waitUntil(5) { testee.rows.value.isEmpty }
        XCTAssertEqual(refreshes.count, 2)
    }

    func test_rows_whenTheMessageIsNotThereAfterTheLoad_shouldNotLoadForEver() throws {
        try save("1")
        open()
        store.remove("1", of: currentSession)
        waitUntil(5) { refreshes.count == 1 }

        refreshes.first?.send()
        waitUntil(5) { testee.rows.value.isEmpty }

        XCTAssertEqual(refreshes.count, 1)
    }

    func test_rows_whenTheConversationHasTheMessageFirst_shouldNotShowItTwoTimes() throws {
        try save("1")
        open()

        // WHEN the message of somebody else, an older one and another text come
        messages.send([makeMessage(authorID: "2"), makeMessage(secondsAgo: 400), makeMessage(body: "other text")])
        // THEN
        XCTAssertEqual(testee.rows.value.map(\.id), ["1"])

        // WHEN
        messages.send([makeMessage()])
        // THEN
        XCTAssertEqual(testee.rows.value, [])
        XCTAssertEqual(refreshes.count, 0)
    }

    // MARK: - Two equal answers

    func test_rows_withEqualAnswers_shouldHideOneForEachMessage() throws {
        try save("1", secondsAgo: 90)
        try save("2", secondsAgo: 85)
        try save("3", secondsAgo: 80)
        open()
        XCTAssertEqual(Set(testee.rows.value.map(\.id)), ["1", "2", "3"])

        messages.send([makeMessage(secondsAgo: 79)])
        XCTAssertEqual(Set(testee.rows.value.map(\.id)), ["2", "3"])

        messages.send([makeMessage(secondsAgo: 79), makeMessage(secondsAgo: 78)])
        XCTAssertEqual(testee.rows.value.map(\.id), ["3"])

        messages.send([makeMessage(secondsAgo: 79), makeMessage(secondsAgo: 78), makeMessage(secondsAgo: 77)])
        XCTAssertEqual(testee.rows.value, [])
    }

    func test_rows_whenAnEqualOneWasTakenWithoutItsID_shouldNotHideThisOneBehindIt() throws {
        try save("2", secondsAgo: 85, takenEqualOnes: [Date().addingTimeInterval(-90): 1])
        messages.send([makeMessage(secondsAgo: 84)])
        open()
        XCTAssertEqual(testee.rows.value.map(\.id), ["2"])

        messages.send([makeMessage(secondsAgo: 84), makeMessage(secondsAgo: 83)])
        XCTAssertEqual(testee.rows.value, [])

        // WHEN the message of the first one is from long before this answer
        try save("2", secondsAgo: 85, takenEqualOnes: [Date().addingTimeInterval(-300): 1])
        messages.send([makeMessage(secondsAgo: 299)])
        open()
        // THEN
        XCTAssertEqual(testee.rows.value.map(\.id), ["2"])
        messages.send([makeMessage(secondsAgo: 299), makeMessage(secondsAgo: 84)])
        XCTAssertEqual(testee.rows.value, [])
    }

    func test_rows_whenTheFirstHasArrivedAndTheSecondIsNotSent_shouldKeepTheSecond() throws {
        let first = makeMessage(secondsAgo: 88)
        messages.send([first])

        // WHEN the second still waits, or the server has said that it is not there
        for isKnownMissing in [false, true] {
            try save("2", secondsAgo: isKnownMissing ? 700 : 85, otherMessageIDs: [first.id], isKnownMissing: isKnownMissing)
            open()
            // THEN
            XCTAssertEqual(testee.rows.value.map(\.id), ["2"])
            XCTAssertEqual(testee.rows.value.first?.state, isKnownMissing ? .notSent : .waiting)
        }
    }

    // MARK: - Private helpers

    private func open() {
        testee = .init(
            store: store,
            session: currentSession,
            conversationID: conversationID.eraseToAnyPublisher(),
            messages: messages.eraseToAnyPublisher(),
            refresh: { [weak self] in
                let refresh = PassthroughSubject<Void, Never>()
                self?.refreshes.append(refresh)
                return refresh.eraseToAnyPublisher()
            }
        )
    }

    private func save(
        _ id: String,
        kind: MessageDraft.Kind = .reply,
        conversationID: String = AnswersOnTheirWayTests.testData.conversationID,
        secondsAgo: TimeInterval = 90,
        isSent: Bool = true,
        isRefused: Bool = false,
        otherMessageIDs: Set<String>? = nil,
        takenEqualOnes: [Date: Int]? = nil,
        isKnownMissing: Bool? = nil,
        hasOnlyLeftOutFiles: Bool? = nil
    ) throws {
        let content = MessageDraft.Content(recipients: [testData.recipient], text: testData.text)
        let sentAt = Date().addingTimeInterval(-secondsAgo)
        var attempt = SendAttempt(
            parameters: .init(subject: "", body: testData.text, recipientIDs: ["2"], bulkMessage: false),
            isAnswer: true,
            startedAt: sentAt
        )
        attempt.otherMessageIDs = otherMessageIDs
        attempt.takenEqualOnes = takenEqualOnes
        var draft = MessageDraft.make(id: id, session: currentSession, kind: kind, conversationID: conversationID, content: content)
        draft.isSendFailed = isSent
        draft.isKnownMissing = isKnownMissing
        draft.hasOnlyLeftOutFiles = hasOnlyLeftOutFiles
        if isSent, !isRefused {
            draft.attempts = [attempt]
            draft.lastSentAt = sentAt
            draft.sentContent = content
        }
        try store.save(draft, of: currentSession)
    }

    private func makeMessage(
        authorID: String? = nil,
        body: String = AnswersOnTheirWayTests.testData.text,
        secondsAgo: TimeInterval = 80
    ) -> ConversationMessage {
        .make(from: .make(
            id: "\(authorID ?? "")\(body)\(secondsAgo)",
            created_at: Date().addingTimeInterval(-secondsAgo),
            body: body,
            author_id: authorID ?? currentSession.userID
        ))
    }
}
