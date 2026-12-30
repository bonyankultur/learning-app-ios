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
import CoreData
import TestsFoundation
import XCTest

/// Canvas lowers its number of unread conversations for each request that makes one read, also if two of them mean the same one. So the server must
/// hear it one time at each opening, whatever the way.
final class ReadConversationTests: CoreTestCase {

    private static let conversationID = "42"

    private var testee: MessageDetailsInteractorLive!
    private var stateOnServer: ConversationWorkflowState!
    /// The states that the app has sent.
    private var sentStates: [ConversationWorkflowState] = []
    private var hasNetwork = true
    private var subscriptions = Set<AnyCancellable>()

    override func setUp() {
        super.setUp()
        stateOnServer = .unread
        sentStates = []
        hasNetwork = true
        ConversationNews.shared.forget(currentSession)
        mockServer()
    }

    override func tearDown() {
        subscriptions.removeAll()
        ConversationNews.shared.forget(currentSession)
        TabBarBadgeCounts.unreadMessageCount = 0
        testee = nil
        super.tearDown()
    }

    func test_open_fromANotice_shouldTellItOnce() {
        open()
        waitUntil(5) { sentStates == [.read] }

        // WHEN more loads follow, for example at a notice
        XCTAssertFinish(testee.refresh())
        XCTAssertFinish(testee.refresh())
        drainMainQueue()

        XCTAssertEqual(sentStates, [.read])
        XCTAssertEqual(testee.conversation.value.first?.workflowState, .read)
    }

    func test_open_whenTwoLoadsAreOnTheirWay_shouldTellItOnce() {
        testee = MessageDetailsInteractorLive(env: environment, conversationID: Self.conversationID)
        testee.refresh().sink {}.store(in: &subscriptions)
        testee.refresh().sink {}.store(in: &subscriptions)
        waitUntil(5) { !sentStates.isEmpty }
        drainMainQueue()

        XCTAssertEqual(sentStates, [.read])
    }

    func test_open_fromTheList_shouldTellItOnce() throws {
        for isTapSlower in [false, true] {
            stateOnServer = .unread
            sentStates = []
            ConversationNews.shared.forget(currentSession)
            let put = mockServer()
            // Its first load takes away the rows that the server does not have
            let list = makeList()
            drainMainQueue()
            let row = makeRow()
            if isTapSlower { put.suspend() }

            // WHEN the list and the talk ask in the same moment
            list.updateState(message: row, state: .read).sink {}.store(in: &subscriptions)
            open()
            drainMainQueue()
            if isTapSlower { put.resume() }
            waitUntil(5) { !sentStates.isEmpty }
            XCTAssertFinish(testee.refresh())
            drainMainQueue()

            // THEN
            XCTAssertEqual(sentStates, [.read], "tap slower: \(isTapSlower)")
            XCTAssertEqual(row.state, .read)
        }
    }

    func test_open_whenItIsReadOrArchived_shouldTellNothing() {
        for state in [ConversationWorkflowState.read, .archived] {
            stateOnServer = state
            open()
            drainMainQueue()
            XCTAssertEqual(sentStates, [], state.rawValue)
        }
    }

    func test_open_withoutANetwork_shouldTellItWithTheFirstAnswer() {
        Conversation.make(from: .make(id: Self.conversationID, workflow_state: .unread, messages: [.make()]))
        let list = makeList()
        drainMainQueue()
        let row = makeRow()

        // WHEN the person taps the row and reads the saved messages
        hasNetwork = false
        mockServer()
        list.updateState(message: row, state: .read).sink {}.store(in: &subscriptions)
        open()
        drainMainQueue()
        // THEN the server has not heard it
        XCTAssertEqual(sentStates, [])

        // WHEN the network is back
        hasNetwork = true
        mockServer()
        XCTAssertFinish(testee.refresh())
        waitUntil(5) { !sentStates.isEmpty }
        XCTAssertFinish(testee.refresh())
        // THEN
        XCTAssertEqual(sentStates, [.read])
    }

    func test_markedAsUnread_shouldStaySoUntilTheNextOpening() {
        open()
        waitUntil(5) { sentStates == [.read] }

        // WHEN the person makes it unread, and something loads in the background
        testee.updateState(messageId: Self.conversationID, state: .unread).sink(receiveCompletion: { _ in }, receiveValue: { _ in }).store(in: &subscriptions)
        XCTAssertFinish(testee.refresh())
        waitUntil(5) { sentStates.count == 2 }
        XCTAssertFinish(testee.refresh())
        drainMainQueue()
        // THEN
        XCTAssertEqual(sentStates, [.read, .unread])
        XCTAssertEqual(stateOnServer, .unread)
        XCTAssertEqual(testee.conversation.value.first?.workflowState, .unread)

        // WHEN the person opens it again
        open()
        waitUntil(5) { sentStates.count == 3 }
        // THEN
        XCTAssertEqual(sentStates, [.read, .unread, .read])
    }

    func test_newMessage_whenTheTalkIsOpen_shouldBeToldAgain() {
        open()
        waitUntil(5) { sentStates == [.read] }
        drainMainQueue()

        // WHEN somebody writes, and the talk loads
        stateOnServer = .unread
        XCTAssertFinish(testee.refresh())
        waitUntil(5) { sentStates.count == 2 }

        XCTAssertEqual(sentStates, [.read, .read])
    }

    func test_newMessage_whenItComesBetweenTwoLoads_shouldBeTold() {
        stateOnServer = .read
        open()
        drainMainQueue()
        let request = GetConversationRequest(id: Self.conversationID, include: [.participant_avatars])

        // WHEN somebody writes after the first question and before the second one
        let first = api.mock(request, value: .make(id: Self.conversationID, workflow_state: .read, messages: [.make()]))
        first.suspend()
        testee.refresh().sink {}.store(in: &subscriptions)
        let second = api.mock(request, value: .make(id: Self.conversationID, workflow_state: .unread, messages: [.make()]))
        second.suspend()
        testee.refresh().sink {}.store(in: &subscriptions)
        first.resume()
        drainMainQueue()
        XCTAssertEqual(sentStates, [])
        second.resume()
        waitUntil(5) { !sentStates.isEmpty }
        drainMainQueue()

        // THEN
        XCTAssertEqual(sentStates, [.read])
    }

    // MARK: - Private helpers

    private func open() {
        testee = MessageDetailsInteractorLive(env: environment, conversationID: Self.conversationID)
        XCTAssertFinish(testee.refresh())
    }

    private func makeList() -> InboxMessageInteractorLive {
        InboxMessageInteractorLive(env: environment, tabBarCountUpdater: .init(), messageListStateUpdater: .init())
    }

    private func makeRow() -> InboxMessageListItem {
        let row = InboxMessageListItem.make(id: Self.conversationID, in: databaseClient)
        row.scopeFilter = InboxMessageScope.inbox.rawValue
        row.state = .unread
        return row
    }

    /// - returns: The request that changes the state.
    @discardableResult
    private func mockServer() -> APIMock {
        api.mock(GetConversationRequest(id: Self.conversationID, include: [.participant_avatars])) { [unowned self] _ in
            guard hasNetwork else { return (nil, nil, URLError(.notConnectedToInternet)) }
            return (.make(id: Self.conversationID, workflow_state: stateOnServer, messages: [.make()]), nil, nil)
        }
        // The same address for each state, so the body tells which one it is
        let request = PutConversationRequest(id: Self.conversationID, workflowState: .read)
        return api.mock(request) { [unowned self] request in
            guard hasNetwork else { return (nil, nil, URLError(.notConnectedToInternet)) }
            let text = request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let state = [ConversationWorkflowState.unread, .read, .archived].first { text.contains("\"\($0.rawValue)\"") }
            guard let state else { return (nil, nil, URLError(.badServerResponse)) }
            sentStates.append(state)
            stateOnServer = state
            return (.make(id: Self.conversationID, workflow_state: state), nil, nil)
        }
    }
}
