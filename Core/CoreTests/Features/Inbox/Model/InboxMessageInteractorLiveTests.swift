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

class InboxMessageInteractorLiveTests: CoreTestCase {
    private var testee: InboxMessageInteractorLive!
    private var tabBarUpdaterMock: TabBarMessageCountUpdaterMock!
    private var messageListStateUpdaterMock: MessageListStateUpdaterMock!
    private var subscriptions = Set<AnyCancellable>()

    override func setUp() {
        super.setUp()
        tabBarUpdaterMock = TabBarMessageCountUpdaterMock()
        messageListStateUpdaterMock = MessageListStateUpdaterMock()
        testee = InboxMessageInteractorLive(env: environment,
                                            tabBarCountUpdater: tabBarUpdaterMock,
                                            messageListStateUpdater: messageListStateUpdaterMock)
    }

    override func tearDown() {
        super.tearDown()
        subscriptions.removeAll()
        TabBarBadgeCounts.unreadMessageCount = 0
    }

    func testReadsMessagesFromUseCase() {
        mockMessageList(entities: [
                            .make(id: "3",
                                  workflow_state: .read,
                                  starred: true,
                                  properties: [.attachments])
                        ],
                        scope: .starred,
                        context: Context(.course, id: "3"))

        testee
            .setContext(Context(.course, id: "3"))
            .sink()
            .store(in: &subscriptions)
        testee
            .setScope(.starred)
            .sink()
            .store(in: &subscriptions)

        waitForState()
        XCTAssertEqual(testee.state.value, .data)
        XCTAssertEqual(testee.messages.value.count, 1)
        XCTAssertEqual(testee.messages.value.first?.id, "3")
    }

    func test_unreadMessageCount_shouldBeTheOneOfTheServerAndNotOfTheRows() {
        let context = Context(.course, id: "3244")
        mockMessageList(entities: [.make(id: "1", workflow_state: .unread)], scope: .inbox, context: context)
        api.mock(GetConversationsUnreadCountRequest(), value: .init(unread_count: 42))

        testee.setContext(context).sink().store(in: &subscriptions)
        testee.refresh().sink().store(in: &subscriptions)
        waitForState()

        waitUntil(5, shouldFail: true) { TabBarBadgeCounts.unreadMessageCount == 42 }
        XCTAssertEqual(testee.messages.value.count, 1)
    }

    func testRefreshesMessagesList() {
        // There was no mock at the initialization of the interactor
        // so it stays in the loading state
        XCTAssertEqual(testee.state.value, .loading)
        XCTAssertEqual(testee.messages.value.count, 0)
        mockMessageList(entities: [.make(id: "1")],
                        scope: .inbox,
                        context: nil)

        testee
            .refresh()
            .sink()
            .store(in: &subscriptions)

        waitForState()
        XCTAssertEqual(testee.state.value, .data)
        XCTAssertEqual(testee.messages.value.count, 1)
        XCTAssertEqual(testee.messages.value.first?.id, "1")
    }

    func test_loadNewest_shouldBringNewRowsIntoTheList() {
        mockMessageList(entities: [.make(id: "1", last_message_at: Clock.now.addingTimeInterval(-600), last_authored_message_at: nil)], scope: .inbox, context: nil)

        // WHEN the list has nothing yet
        XCTAssertSingleOutputEquals(testee.loadNewest { $0(true) }, true)
        waitUntil(5) { testee.state.value == .data }
        // THEN
        XCTAssertEqual(testee.messages.value.map(\.id), ["1"])

        // WHEN somebody writes
        mockMessageList(
            entities: [
                .make(id: "2", last_message_at: Clock.now.addingTimeInterval(-60), last_authored_message_at: nil),
                .make(id: "1", last_message_at: Clock.now.addingTimeInterval(-600), last_authored_message_at: nil)
            ],
            scope: .inbox,
            context: nil
        )
        XCTAssertSingleOutputEquals(testee.loadNewest { $0(true) }, true)
        // THEN
        waitUntil(5) { testee.messages.value.count == 2 }
        XCTAssertEqual(testee.messages.value.map(\.id), ["2", "1"])
    }

    func test_loadNewest_whenTheServerDoesNotAnswer_shouldSayItAndKeepTheRows() {
        mockMessageList(entities: [.make(id: "1")], scope: .inbox, context: nil)
        XCTAssertFinish(testee.refresh())
        waitUntil(5) { testee.state.value == .data }
        api.mock(GetInboxMessageList(currentUserId: "1"), error: URLError(.notConnectedToInternet))

        XCTAssertSingleOutputEquals(testee.loadNewest { $0(true) }, false)

        XCTAssertEqual(testee.messages.value.map(\.id), ["1"])
    }

    // MARK: - One place for each conversation

    /// Each conversation must stand in the list one time and at the place that Canvas gives it, whatever loads the list.
    func test_answerInATalkOfTheSecondPage_shouldNotMoveItOrLoseIt() {
        Clock.mockNow(Date.make(year: 2025, month: 9, day: 15, hour: 12))
        defer { Clock.reset() }
        // The number of a conversation says how many hours old it is
        var server = (1...40).map { ServerTalk(id: "\($0)", lastMessageAt: Clock.now.addingTimeInterval(-3600 * Double($0))) }
        let assertList = { [unowned self] (count: Int, step: String, line: UInt) in
            let expected = Array(server.sorted { $0.lastMessageAt > $1.lastMessageAt }.map(\.id).prefix(count))
            waitUntil(5) { testee.messages.value.map(\.messageId) == expected }
            XCTAssertEqual(testee.messages.value.map(\.messageId), expected, step, line: line)
        }
        mockPages(server)
        XCTAssertFinish(testee.refresh())
        XCTAssertFinish(testee.loadNextPage())
        assertList(40, "both pages", #line)

        // WHEN the person answers in a talk of the second page
        Conversation.make(from: .make(id: "35"))
        server[34].ownText = "some own answer"
        AddMessage(conversationID: "35", body: "some own answer").write(response: server[34].answer, urlResponse: nil, to: databaseClient)
        try? databaseClient.save()
        // THEN
        assertList(40, "after the answer", #line)
        XCTAssertEqual(textOfTalk("35"), "some own answer")

        // WHEN somebody writes in another talk, and a notice comes
        server[6].lastMessageAt = Clock.now
        mockPages(server)
        XCTAssertSingleOutputEquals(testee.loadNewest { $0(true) }, true)
        // THEN
        assertList(40, "after the notice", #line)
        XCTAssertEqual(textOfTalk("35"), "some own answer")

        // WHEN the person pulls the list down
        XCTAssertFinish(testee.refresh())
        // THEN it has the first page
        assertList(20, "after the pull", #line)

        // WHEN the next page comes
        XCTAssertFinish(testee.loadNextPage())
        // THEN
        assertList(40, "after the next page", #line)
        XCTAssertEqual(textOfTalk("35"), "some own answer")

        // WHEN the app starts again
        testee = InboxMessageInteractorLive(
            env: environment,
            tabBarCountUpdater: tabBarUpdaterMock,
            messageListStateUpdater: messageListStateUpdaterMock
        )
        XCTAssertFinish(testee.refresh())
        XCTAssertFinish(testee.loadNextPage())
        // THEN
        assertList(40, "after a new start", #line)
    }

    /// Canvas gives no date for an own answer if somebody else began the conversation.
    func test_answerInATalkThatTheOtherBegan_shouldShowItsDateAfterEachLoad() {
        Clock.mockNow(Date.make(year: 2025, month: 9, day: 15, hour: 12))
        defer { Clock.reset() }
        var server = (1...40).map { ServerTalk(id: "\($0)", lastMessageAt: Clock.now.addingTimeInterval(-3600 * Double($0)), isBegunByOther: true) }
        // From the database: the page hears of a load a moment later, and until then it has the old rows with the right date.
        let savedRows = { [unowned self] () -> [InboxMessageListItem] in
            databaseClient.fetch(scope: GetInboxMessageList(currentUserId: currentSession.userID).scope)
        }
        let assertDate = { (id: String, date: Date, step: String, line: UInt) in
            let row = savedRows().first { $0.messageId == id }
            XCTAssertEqual(row?.shownDateRaw, date, step, line: line)
            XCTAssertEqual(row?.dateRaw, server.first { $0.id == id }?.lastMessageAt, step, line: line)
        }
        let answer = { [unowned self] (id: String, text: String, messageID: String, date: Date) in
            server[(Int(id) ?? 1) - 1].ownText = text
            let message = APIConversationMessage.make(id: messageID, created_at: date, body: text, author_id: currentSession.userID)
            let response = APIConversation.make(id: id, last_message: text, last_authored_message: nil, last_authored_message_at: nil, messages: [message])
            AddMessage(conversationID: id, body: text).write(response: response, urlResponse: nil, to: databaseClient)
            try? databaseClient.save()
            mockPages(server)
            // As after a new start. The list must know it from the saved messages.
            ConversationNews.shared.forget(currentSession)
        }
        for id in ["7", "35"] { Conversation.make(from: .make(id: id)) }
        mockPages(server)
        XCTAssertFinish(testee.refresh())
        XCTAssertFinish(testee.loadNextPage())
        waitUntil(5) { testee.messages.value.count == 40 }

        // WHEN the person answers for the first time, and pulls the list down
        let first = Clock.now.addingTimeInterval(-120)
        answer("7", "some answer", "701", first)
        answer("35", "some answer", "3501", first)
        XCTAssertFinish(testee.refresh())
        // THEN
        assertDate("7", first, "after a pull", #line)

        // WHEN the next page comes
        XCTAssertFinish(testee.loadNextPage())
        // THEN
        assertDate("35", first, "on the next page", #line)

        // WHEN the person answers once more, and a notice comes
        let second = Clock.now.addingTimeInterval(-60)
        answer("7", "some second answer", "702", second)
        XCTAssertSingleOutputEquals(testee.loadNewest { $0(true) }, true)
        // THEN
        assertDate("7", second, "after the second answer", #line)

        // WHEN the app starts again
        testee = InboxMessageInteractorLive(
            env: environment,
            tabBarCountUpdater: tabBarUpdaterMock,
            messageListStateUpdater: messageListStateUpdaterMock
        )
        XCTAssertFinish(testee.refresh())
        // THEN
        assertDate("7", second, "after a new start", #line)
        XCTAssertEqual(savedRows().map(\.messageId), (1...20).map { "\($0)" })

        // WHEN the other one writes
        server[6].lastMessageAt = Clock.now
        server[6].ownText = nil
        mockPages(server)
        XCTAssertFinish(testee.refresh())
        // THEN
        assertDate("7", Clock.now, "after their message", #line)
    }

    func test_answerDuringALoad_shouldKeepItsText() {
        Clock.mockNow(Date.make(year: 2025, month: 9, day: 15, hour: 12))
        defer { Clock.reset() }
        let server = (1...40).map { ServerTalk(id: "\($0)", lastMessageAt: Clock.now.addingTimeInterval(-3600 * Double($0))) }
        mockPages(server)
        XCTAssertFinish(testee.refresh())
        XCTAssertFinish(testee.loadNextPage())
        let write = { [unowned self] (id: String) in
            InboxMessageListItem.didWrite("some own answer", at: Clock.now, in: id, of: currentSession.uniqueID, client: databaseClient)
        }

        // WHEN the server has made its answers for a pull and for the next page before the own answers
        mockPages(server, didAnswer: { write("7") }, didAnswerNext: { write("35") })
        XCTAssertFinish(testee.refresh())
        XCTAssertFinish(testee.loadNextPage())
        // THEN
        waitUntil(5) { testee.messages.value.count == 40 }
        XCTAssertEqual(textOfTalk("7"), "some own answer")
        XCTAssertEqual(testee.messages.value.first { $0.messageId == "7" }?.shownDateRaw, Clock.now)
        XCTAssertEqual(textOfTalk("35"), "some own answer")
        XCTAssertEqual(textOfTalk("36"), "some text")
    }

    func test_loadNextPage_whenTheOwnAnswerWasDeletedBeforeIt_shouldShowTheTextOfTheServer() {
        Clock.mockNow(Date.make(year: 2025, month: 9, day: 15, hour: 12))
        defer { Clock.reset() }
        let server = (1...40).map { ServerTalk(id: "\($0)", lastMessageAt: Clock.now.addingTimeInterval(-3600 * Double($0))) }
        mockPages(server)
        XCTAssertFinish(testee.refresh())

        // WHEN the person answers, deletes the answer on another device, and scrolls down after that
        InboxMessageListItem.didWrite("some own answer", at: Clock.now, in: "35", of: currentSession.uniqueID, client: databaseClient)
        XCTAssertFinish(testee.loadNextPage())

        // THEN
        waitUntil(5) { testee.messages.value.count == 40 }
        XCTAssertEqual(textOfTalk("35"), "some text")
    }

    func test_loadNewest_afterAnUpdateOfTheApp_shouldLoadAllOnceAtMost() throws {
        Clock.mockNow(Date.make(year: 2025, month: 9, day: 15, hour: 12))
        defer { Clock.reset() }
        let server = (1...40).map { ServerTalk(id: "\($0)", lastMessageAt: Clock.now.addingTimeInterval(-3600 * Double($0))) }
        var firstPageCount = 0
        mockPages(server)
        XCTAssertFinish(testee.refresh())
        // The page hears of the rows a moment after the answer. Before that, each notice loads all, and there is no gap to find.
        waitUntil(5, shouldFail: true) { testee.state.value == .data && testee.messages.value.count == 20 }
        // The older version has saved each row at the date of an own answer
        testee.messages.value.forEach { $0.dateRaw = $0.dateRaw?.addingTimeInterval(1800) }
        try databaseClient.save()
        let rows: [InboxMessageListItem] = databaseClient.fetch(scope: .all)
        XCTAssertEqual(rows.compactMap(\.dateRaw).sorted(by: >), server.prefix(20).map { $0.lastMessageAt.addingTimeInterval(1800) })
        mockPages(server, didAnswer: { firstPageCount += 1 })

        // WHEN the first notice comes
        XCTAssertEqual(testee.state.value, .data)
        XCTAssertSingleOutputEquals(testee.loadNewest { $0(true) }, true)
        // THEN it finds no known place, and loads all
        XCTAssertEqual(firstPageCount, 2)
        waitUntil(5) { testee.messages.value.first?.dateRaw == server[0].lastMessageAt }
        XCTAssertEqual(testee.messages.value.map(\.messageId), server.prefix(20).map(\.id))

        // WHEN the next one comes
        XCTAssertSingleOutputEquals(testee.loadNewest { $0(true) }, true)
        // THEN
        XCTAssertEqual(firstPageCount, 3)
    }

    private struct ServerTalk {
        let id: String
        var lastMessageAt: Date
        var ownText: String?
        /// Then Canvas does not say that the text is an own one.
        var isBegunByOther = false

        /// An own answer is the newest text, but the date stays the one of the last message of somebody else.
        var answer: APIConversation {
            .make(
                id: id,
                last_message: ownText ?? "some text",
                last_message_at: lastMessageAt,
                last_authored_message: isBegunByOther ? nil : ownText,
                last_authored_message_at: isBegunByOther || ownText == nil ? nil : Clock.now
            )
        }
    }

    private func textOfTalk(_ id: String) -> String? {
        testee.messages.value.first { $0.messageId == id }?.message
    }

    /// As Canvas: in the order of the last message of somebody else, and 20 on a page.
    /// - parameters:
    ///   - didAnswer: Happens when the answer with the first page is made, and before the app has it.
    ///   - didAnswerNext: The same for the second page.
    private func mockPages(_ talks: [ServerTalk], didAnswer: @escaping () -> Void = {}, didAnswerNext: @escaping () -> Void = {}) {
        let inOrder = talks.sorted { $0.lastMessageAt > $1.lastMessageAt }.map(\.answer)
        let firstPage = GetConversationsRequest(include: [.participant_avatars], perPage: 20, scope: InboxMessageScope.inbox.apiScope, filter: nil)
        api.mock(firstPage) { _ in
            let header = ["Link": "<https://next.url>; rel=\"next\""]
            didAnswer()
            return (Array(inOrder.prefix(20)), HTTPURLResponse(url: .make(), statusCode: 200, httpVersion: nil, headerFields: header), nil)
        }
        api.mock(GetNextRequest<[APIConversation]>(path: "https://next.url")) { _ in
            didAnswerNext()
            return (Array(inOrder.dropFirst(20)), nil, nil)
        }
    }

    func testUpdatesMessageState() {
        // MARK: - GIVEN
        mockMessageList(entities: [.make(id: "1")],
                        scope: .unread,
                        context: nil)
        testee
            .setScope(.unread)
            .sink()
            .store(in: &subscriptions)
        waitForState()
        let messages: [InboxMessageListItem] = databaseClient.fetch(scope: .all)
        XCTAssertEqual(messages.count, 1)

        let stateUploadExpectation = expectation(description: "state uploaded to API")
        api.mock(withData: PutConversationRequest(id: "1", workflowState: .read)) { _ in
            stateUploadExpectation.fulfill()
            return (nil, nil, nil)
        }

        // MARK: - WHEN
        testee
            .updateState(message: messages.first!, state: .read)
            .sink()
            .store(in: &subscriptions)

        // MARK: - THEN
        waitForExpectations(timeout: 1)
        XCTAssertEqual(tabBarUpdaterMock.receivedNewState, .read)
        XCTAssertEqual(tabBarUpdaterMock.receivedOldState, .unread)
        XCTAssertEqual(messageListStateUpdaterMock.receivedMessage, messages.first!)
        XCTAssertEqual(messageListStateUpdaterMock.receivedState, .read)
    }

    func testUpdatesNextPageFlag() {
        // MARK: - GIVEN
        mockMessageListWithNextPage()

        // MARK: - WHEN
        testee
            .refresh()
            .sink()
            .store(in: &subscriptions)

        // MARK: - THEN
        waitForState()
        XCTAssertTrue(testee.hasNextPage.value)
    }

    func testRequestsNextPage() {
        // Given - 1
        mockMessageListWithNextPage()

        // When
        testee
            .refresh()
            .sink()
            .store(in: &subscriptions)

        // Then
        waitForState(.data)

        // Given -2
        api.mock(url: URL(string: "https://next.url?no_verifiers=1")!, error: NSError.instructureError("2nd page error"))

        var isNotUpdated = false
        testee.isNotUpdated.sink { isNotUpdated = $0 }.store(in: &subscriptions)

        // When
        testee
            .loadNextPage()
            .sink()
            .store(in: &subscriptions)

        // Then the messages of the first page stay, with a quiet line
        waitUntil(5, shouldFail: true) { isNotUpdated }
        XCTAssertEqual(testee.state.value, .data)
    }

    // MARK: - Sent messages without an answer

    func test_unansweredMessages_shouldStandUnderAllAndNotCountAsUnread() {
        mockMessageList(entities: [.make(id: "1", workflow_state: .unread)], scope: .inbox, context: nil)
        api.mock(
            GetUnansweredSentMessages(context: nil, currentUserID: "1"),
            value: [.make(id: "7", workflow_state: .unread, last_message: nil, last_message_at: nil)]
        )
        api.mock(GetConversationsUnreadCountRequest(), value: .init(unread_count: 1))

        testee.refresh().sink().store(in: &subscriptions)
        waitUntil(5) { testee.messages.value.count == 2 }

        XCTAssertEqual(Set(testee.messages.value.map(\.id)), ["1", "7"])
        waitUntil(5, shouldFail: true) { TabBarBadgeCounts.unreadMessageCount == 1 }
    }

    func test_unansweredMessages_whenSentWithAnotherFilter_shouldBeAskedForAgain() {
        var askCount = 0
        api.mock(GetUnansweredSentMessages(context: nil, currentUserID: "1").request) { _ in
            askCount += 1
            return ([], nil, nil)
        }
        testee.refresh().sink().store(in: &subscriptions)
        waitUntil(5) { askCount == 1 }
        testee.setContext(.course("42")).sink().store(in: &subscriptions)

        // WHEN nothing was sent
        testee.setContext(nil).sink().store(in: &subscriptions)
        drainMainQueue()
        // THEN the saved answer is good enough
        XCTAssertEqual(askCount, 1)

        // WHEN the person sends a message in the course
        testee.setContext(.course("42")).sink().store(in: &subscriptions)
        CreateConversation(subject: "", body: "", recipientIDs: ["2"]).write(response: [.make(id: "7")], urlResponse: nil, to: databaseClient)
        testee.setContext(nil).sink().store(in: &subscriptions)
        // THEN
        waitUntil(5) { askCount == 2 }
        XCTAssertEqual(askCount, 2)
    }

    func test_unansweredMessages_inTheChildsView_shouldNotBeAskedFor() {
        environment.currentSession = currentSession.childView(of: .make(id: "42"))
        api.mock(GetUnansweredSentMessages(context: nil, currentUserID: "42").request) { _ in
            XCTFail("The child's view asks for sent messages")
            return (nil, nil, nil)
        }

        testee = InboxMessageInteractorLive(
            env: environment,
            tabBarCountUpdater: tabBarUpdaterMock,
            messageListStateUpdater: messageListStateUpdaterMock
        )
        testee.refresh().sink().store(in: &subscriptions)
        drainMainQueue()
    }

    func test_rowsToShow_shouldLetAnOldSentMessageWaitForItsPage() {
        let rows = [
            makeRow("1", daysAgo: 1, isSent: true),
            makeRow("2", daysAgo: 2),
            makeRow("3", daysAgo: 3, isSent: true)
        ]

        // WHEN the server has older messages
        XCTAssertEqual(InboxMessageInteractorLive.rowsToShow(rows, hasOlderRows: true).map(\.messageId), ["1", "2"])
        // WHEN all are there
        XCTAssertEqual(InboxMessageInteractorLive.rowsToShow(rows, hasOlderRows: false).map(\.messageId), ["1", "2", "3"])
        // WHEN there is no other message
        XCTAssertEqual(InboxMessageInteractorLive.rowsToShow([rows[2]], hasOlderRows: true).map(\.messageId), ["3"])
    }

    private func makeRow(_ id: String, daysAgo: Int, isSent: Bool = false) -> InboxMessageListItem {
        let row = InboxMessageListItem.make(id: id, in: databaseClient)
        row.dateRaw = Date.make(year: 2025, month: 9, day: 15 - daysAgo)
        row.isSent = isSent
        row.scopeFilter = InboxMessageScope.inbox.rawValue
        return row
    }

    private func waitForState(_ expectedState: StoreState = .data) {
        let stateReached = expectation(description: "state reached")
        testee
            .state
            // The same state can come again later in the test.
            .first { $0 == expectedState }
            .sink { _ in stateReached.fulfill() }
            .store(in: &subscriptions)
        wait(for: [stateReached], timeout: 3)
    }

    private func mockMessageListWithNextPage() {
        let request = GetConversationsRequest(include: [.participant_avatars],
                                              perPage: 20,
                                              scope: InboxMessageScope.inbox.apiScope,
                                              filter: nil)
        api.mock(request) { _ in
            let responseHeaders: [String: String] = [
                "Link": "<https://next.url>; rel=\"next\""
            ]
            let urlResponse = HTTPURLResponse(url: .make(),
                                              statusCode: 200,
                                              httpVersion: nil,
                                              headerFields: responseHeaders)
            return ([.make(id: "1")], urlResponse, nil)
        }
    }

    private func mockMessageList(entities: [APIConversation],
                                 scope: InboxMessageScope,
                                 context: Context?) {
        let messageListUseCase = GetInboxMessageList(currentUserId: "1")
        messageListUseCase.messageScope = scope
        messageListUseCase.context = context

        api.mock(messageListUseCase, value: entities)
    }
}

private class TabBarMessageCountUpdaterMock: TabBarMessageCountUpdater {
    private(set) var receivedOldState: ConversationWorkflowState?
    private(set) var receivedNewState: ConversationWorkflowState?

    override func updateBadgeCount(oldState: ConversationWorkflowState,
                                   newState: ConversationWorkflowState) {
        receivedOldState = oldState
        receivedNewState = newState
    }
}

private class MessageListStateUpdaterMock: MessageListStateUpdater {
    private(set) var receivedMessage: InboxMessageListItem?
    private(set) var receivedState: ConversationWorkflowState?

    override func update(message: InboxMessageListItem,
                         newState: ConversationWorkflowState) {
        receivedMessage = message
        receivedState = newState
    }
}
