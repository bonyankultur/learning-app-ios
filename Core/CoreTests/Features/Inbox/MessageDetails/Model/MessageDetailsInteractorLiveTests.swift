//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

class MessageDetailsInteractorLiveTests: CoreTestCase {
    private var testee: MessageDetailsInteractorLive!
    private var subscriptions = Set<AnyCancellable>()
    private let conversationID = "1"

    override func setUp() {
        super.setUp()
        mockConversation()

        testee = MessageDetailsInteractorLive(env: environment, conversationID: conversationID)

        waitForState(.data)
    }

    override func tearDown() {
        subscriptions.removeAll()
        super.tearDown()
    }

    func testPopulatesListItems() {
        XCTAssertEqual(testee.state.value, .data)
        XCTAssertEqual(testee.subject.value, "Subject")
        XCTAssertEqual(testee.messages.value[0].body, "Body")
        XCTAssertEqual(testee.starred.value, true)
    }

    func testRefresh() {
        let getConversationRequest = GetConversationRequest(id: conversationID, include: [.participant_avatars])
        api.mock(getConversationRequest, value: nil, response: nil, error: NSError.instructureError("Failed"))
        var isNotUpdated = false
        testee.isNotUpdated.sink { isNotUpdated = $0 }.store(in: &subscriptions)
        XCTAssertFinish(testee.refresh())
        // The saved message stays, with a quiet line.
        waitUntil(5, shouldFail: true) { isNotUpdated }
        XCTAssertEqual(testee.state.value, .data)

        mockConversation()

        XCTAssertFinish(testee.refresh())
        waitUntil(5, shouldFail: true) { !isNotUpdated }

        XCTAssertEqual(testee.state.value, .data)
        XCTAssertEqual(testee.subject.value, "Subject")
    }

    func test_init_whenTheConversationWasLoadedAMomentAgo_shouldStillAskForNewMessages() {
        mockConversation(body: "some new text")

        // WHEN the person opens it again
        testee = MessageDetailsInteractorLive(env: environment, conversationID: conversationID)

        // THEN
        waitUntil(5) { testee.messages.value.first?.body == "some new text" }
        XCTAssertEqual(testee.messages.value.map(\.body), ["some new text"])
    }

    func test_state_whileTheServerHasNotAnswered_shouldBeDataOnlyWithSavedMessages() {
        let answer = mockConversation(body: "some new text")
        answer.suspend()

        // WHEN the phone has the messages
        testee = MessageDetailsInteractorLive(env: environment, conversationID: conversationID)
        waitForState(.data)
        // THEN they stand there, and the new ones come later
        waitUntil(5) { !testee.messages.value.isEmpty }
        XCTAssertEqual(testee.messages.value.map(\.body), ["Body"])
        answer.resume()
        waitUntil(5) { testee.messages.value.first?.body == "some new text" }
        XCTAssertEqual(testee.state.value, .data)

        // WHEN only the list has saved the conversation
        Conversation.make(from: .make(id: "42", messages: nil))
        api.mock(GetConversationRequest(id: "42", include: [.participant_avatars]), value: .make(id: "42", messages: [.make()])).suspend()
        testee = MessageDetailsInteractorLive(env: environment, conversationID: "42")
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.state.value, .loading)
    }

    func test_state_withoutANetwork_shouldKeepTheSavedMessages() {
        api.mock(GetConversationRequest(id: conversationID, include: [.participant_avatars]), error: URLError(.notConnectedToInternet))
        testee = MessageDetailsInteractorLive(env: environment, conversationID: conversationID)
        var isNotUpdated = false
        testee.isNotUpdated.sink { isNotUpdated = $0 }.store(in: &subscriptions)

        waitUntil(5, shouldFail: true) { isNotUpdated }

        XCTAssertEqual(testee.state.value, .data)
        XCTAssertEqual(testee.messages.value.map(\.body), ["Body"])
    }

    // MARK: - The number on the tab

    func test_updateState_shouldChangeTheNumberAtOnce() {
        TabBarBadgeCounts.unreadMessageCount = 7
        defer { TabBarBadgeCounts.unreadMessageCount = 0 }
        testee.conversation.value.first?.workflowState = .read

        _ = testee.updateState(messageId: conversationID, state: .unread)

        XCTAssertEqual(TabBarBadgeCounts.unreadMessageCount, 8)
    }

    // MARK: - Answers of the server in another order

    func test_messages_whenAnOwnAnswerArrivesDuringTheFirstLoad_shouldKeepIt() {
        // WHEN the person opens a saved conversation on a slow network
        let slowLoad = mockConversation(subject: "some other subject")
        slowLoad.suspend()
        testee = MessageDetailsInteractorLive(env: environment, conversationID: conversationID)
        waitUntil(5) { testee.messages.value.map(\.id) == ["1"] }
        // and sends an answer, and the server takes it
        send(messageID: "2")
        waitUntil(5) { testee.messages.value.map(\.id) == ["2", "1"] }
        // and then the first load ends, with the messages from before
        slowLoad.resume()
        waitUntil(5) { testee.subject.value == "some other subject" }
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.messages.value.map(\.id), ["2", "1"])

        // WHEN a later load does not have it, for example because it was deleted
        XCTAssertFinish(testee.refresh())
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.messages.value.map(\.id), ["1"])
    }

    func test_messages_whenAnOlderAnswerComesLast_shouldStayTheNewerOnes() {
        let slowLoad = mockConversation(body: "some old text")
        slowLoad.suspend()
        testee = MessageDetailsInteractorLive(env: environment, conversationID: conversationID)
        drainMainQueue()

        // WHEN a push asks again, and its answer comes first
        mockConversation(body: "some new text")
        XCTAssertFinish(testee.refresh())
        waitUntil(5) { testee.messages.value.first?.body == "some new text" }
        slowLoad.resume()
        drainMainQueue()

        // THEN
        XCTAssertEqual(testee.messages.value.map(\.body), ["some new text"])
    }

    func test_state_whenThereIsStillNothingAfterANewTry_shouldSayItAgain() {
        api.mock(GetConversationRequest(id: "42", include: [.participant_avatars]), value: nil)
        testee = MessageDetailsInteractorLive(env: environment, conversationID: "42")
        var states: [StoreState] = []
        testee.state.dropFirst().sink { states.append($0) }.store(in: &subscriptions)
        waitUntil(5) { states.last == .empty }
        states = []

        // WHEN the page shows its ring and asks again
        XCTAssertFinish(testee.refresh())
        waitUntil(5) { !states.isEmpty }

        // THEN
        XCTAssertEqual(states.last, .empty)
    }

    private func send(messageID: String) {
        let answer = AddMessage(conversationID: conversationID, body: "some answer")
        api.mock(answer, value: .make(id: conversationID, messages: [.make(id: messageID, body: "some answer")]))
        answer.fetch(environment: environment)
    }

    func testUpdateStarred() {
        let starred = expectation(description: "Expected state reached")
        starred.assertForOverFulfill = false
        let subscription = testee
            .starred
            .sink {
                if $0 == true {
                    starred.fulfill()
                }
            }

        _ = testee.updateStarred(starred: true)

        wait(for: [starred], timeout: 1)
        subscription.cancel()
    }

    @discardableResult
    private func mockConversation(body: String = "Body", subject: String = "Subject") -> APIMock {
        let message = APIConversationMessage.make(
            id: "1",
            body: body
        )
        let conversation = APIConversation.make(id: "1", subject: subject, workflow_state: .read, starred: true, messages: [message])
        let getConversationRequest = GetConversationRequest(id: conversationID, include: [.participant_avatars])
        return api.mock(getConversationRequest, value: conversation)
    }

    private func waitForState(_ state: StoreState) {
        let stateUpdate = expectation(description: "Expected state reached")
        stateUpdate.assertForOverFulfill = false
        let subscription = testee
            .state
            .sink {
                if $0 == state {
                    stateUpdate.fulfill()
                }
            }
        wait(for: [stateUpdate], timeout: 1)
        subscription.cancel()
    }
}
