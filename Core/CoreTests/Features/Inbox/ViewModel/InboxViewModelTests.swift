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
import CoreData
import TestsFoundation
import XCTest

class InboxViewModelTests: CoreTestCase {
    private var mockInteractor: InboxMessageInteractorMock!
    private var messageInteractor: InboxMessageFavouriteInteractorMock!
    private var inboxSettingsInteractor: InboxSettingsInteractor!
    var testee: InboxViewModel!
    /// How often the watcher has asked for a waiting message.
    private var askedCount = 0

    override func setUp() {
        super.setUp()
        askedCount = 0
        messageInteractor = InboxMessageFavouriteInteractorMock()
        mockInteractor = InboxMessageInteractorMock(context: databaseClient)
        inboxSettingsInteractor = InboxSettingsInteractorPreview()
        testee = InboxViewModel(
            messageInteractor: mockInteractor,
            favouriteInteractor: messageInteractor,
            inboxSettingsInteractor: inboxSettingsInteractor,
            env: environment
        )
    }

    func test_buttonsInTheRowOfTheTabs() {
        let page = InboxViewController(model: testee)
        let topRow = UINavigationItem()

        page.putButtons(in: topRow)
        XCTAssertEqual(testee.hasButtonsInTopRow, true)
        XCTAssertEqual(topRow.leftBarButtonItem?.accessibilityIdentifier, "Inbox.profileButton")
        XCTAssertEqual(topRow.rightBarButtonItem?.accessibilityIdentifier, "Inbox.newMessageButton")

        page.putButtons(in: nil)
        XCTAssertEqual(testee.hasButtonsInTopRow, false)
    }

    func testInteractorStateMappedToViewModel() {
        XCTAssertEqual(testee.state, mockInteractor.state.value)
        XCTAssertEqual(testee.messages.count, 1)
        XCTAssertEqual(testee.messages.first?.id, "D34DB33F")
        XCTAssertEqual(testee.courses.count, 1)
        XCTAssertEqual(testee.courses.first?.courseId, "C0453")
        XCTAssertEqual(testee.hasNextPage, true)
    }

    // MARK: - Inputs

    func testRefreshForwardedToInteractor() {
        let refreshCompleted = expectation(description: "refresh callback received")

        testee.refreshDidTrigger.send {
            refreshCompleted.fulfill()
        }

        waitForExpectations(timeout: 2)
        XCTAssertTrue(mockInteractor.refreshCalled)
    }

    func test_loadNewest_shouldAskAtOnceAndRememberIfItFailed() {
        var completionCount = 0

        // WHEN
        mockInteractor.hasNewest = false
        testee.loadNewest(mayWrite: { $0(true) }, completion: { completionCount += 1 })
        // THEN
        XCTAssertEqual(mockInteractor.loadNewestCount, 1)
        waitUntil(5) { completionCount == 1 }
        XCTAssertEqual(testee.hasMissedNewest, true)

        // WHEN
        mockInteractor.hasNewest = true
        testee.loadNewest(mayWrite: { $0(true) }, completion: { completionCount += 1 })
        waitUntil(5) { completionCount == 2 }
        // THEN
        XCTAssertEqual(testee.hasMissedNewest, false)
    }

    func test_pageDidAppear_shouldAskIfSomethingWasMissed() {
        var askedCount = 0
        testee.didArriveAtNewest = { askedCount += 1 }

        testee.pageDidAppear()
        drainMainQueue()

        XCTAssertEqual(askedCount, 1)
    }

    func testMenuTapRoute() {
        let sourceView = UIViewController()

        testee.menuDidTap.send(WeakViewController(sourceView))

        wait(for: [router.routeExpectation], timeout: 1)
        XCTAssertEqual(router.calls.last?.0, URLComponents(string: "/profile"))
        XCTAssertEqual(router.calls.last?.1, sourceView)
        XCTAssertEqual(router.calls.last?.2, .modal())
    }

    func testMessageTapRoute() {
        let sourceView = UIViewController()

        testee.messageDidTap.send((messageID: "1", controller: WeakViewController(sourceView)))

        wait(for: [router.routeExpectation], timeout: 1)
        XCTAssertEqual(router.calls.last?.0, URLComponents(string: "/conversations/1"))
        XCTAssertEqual(router.calls.last?.1, sourceView)
    }

    func testScopeChangeForwardedToInteractor() {
        XCTAssertEqual(mockInteractor.receivedScope, testee.scope)

        testee.scopeDidChange.send(.starred)

        XCTAssertEqual(mockInteractor.receivedScope, .starred)
    }

    func testContextChangeForwardedToInteractor() {
        let newCourse: InboxCourse = databaseClient.insert()
        newCourse.courseId = "newCourse"
        XCTAssertNil(mockInteractor.receivedContext)

        testee.courseDidChange.send(newCourse)

        XCTAssertEqual(mockInteractor.receivedContext, Context(.course, id: "newCourse"))
    }

    func testStateUpdateForwardedToInteractor() {
        XCTAssertNil(mockInteractor.receivedMessageUpdate)

        testee.updateState.send((messageId: "D34DB33F", state: .archived))

        XCTAssertEqual(mockInteractor.receivedMessageUpdate?.message.messageId, "D34DB33F")
        XCTAssertEqual(mockInteractor.receivedMessageUpdate?.state, .archived)
    }

    func testScrollToBottomEventForwardedToInteractor() {
        XCTAssertFalse(mockInteractor.loadNextPageCalled)

        testee.contentDidScrollToBottom.send()
        RunLoop.main.run(until: Date() + 2)

        XCTAssertTrue(mockInteractor.loadNextPageCalled)
    }

    func test_favouriteMessage_interactorUpdateStarredIsCalled() {
        // Given
        let messageId = "1"
        let favourite = true
        // When
        testee.didTapStar.send((favourite, messageId))
        // Then
        XCTAssertTrue(messageInteractor.updateStarredIsCalled)
    }

    func test_addNewMessage_presentComposeMessageView() {
        // Given
        let viewController = WeakViewController()
        // When
        testee
            .newMessageDidTap
            .send(viewController)
        // Then
        wait(for: [router.showExpectation], timeout: 0.5)
        XCTAssertTrue(router.presented is CoreHostingController<ComposeMessageView>)
    }

    // MARK: - Drafts

    func test_drafts_shouldFollowTheStoreInEveryFilter() throws {
        let store = try makeStoreWithDraft()

        // WHEN the page opens
        XCTAssertEqual(testee.drafts.map(\.id), ["some id"])
        testee.scopeDidChange.send(.sent)
        XCTAssertEqual(testee.drafts.count, 1)

        // WHEN the message has gone out
        store.remove("some id", of: currentSession)
        // THEN
        waitUntil(5) { testee.drafts.isEmpty }
    }

    func test_draftDidTap_shouldOpenIt() throws {
        _ = try makeStoreWithDraft()
        addTeardownBlock { [unowned self] in closeWithoutDraft(router.presented) }

        testee.draftDidTap.send((id: "some id", controller: WeakViewController()))

        wait(for: [router.showExpectation], timeout: 5)
        XCTAssertTrue(router.presented is CoreHostingController<ComposeMessageView>)
    }

    func test_draftDidTap_whenItIsAnAnswer_shouldOpenItsTalk() throws {
        let store = try makeStoreWithDraft()
        Conversation.make(from: .make(id: "42", participants: [.make(id: "2")], audience: ["2"], messages: [.make()]))
        try store.save(makeAnswer(to: "2"), of: currentSession)
        let sourceView = UIViewController()

        testee.draftDidTap.send((id: "some answer", controller: WeakViewController(sourceView)))

        wait(for: [router.routeExpectation], timeout: 5)
        XCTAssertEqual(router.calls.last?.0, URLComponents(string: "/conversations/42"))
        XCTAssertEqual(router.calls.last?.1, sourceView)
        // The field of the talk opens with it
        XCTAssertEqual(store.lastDraft(inConversation: "42", of: currentSession)?.id, "some answer")
    }

    func test_draftDidTap_whenTheTalkCannotShowTheWholeAnswer_shouldOpenThePageOfTheLetter() throws {
        let store = try makeStoreWithDraft()
        addTeardownBlock { ["some answer", "some newer answer"].forEach { store.setOpen(false, $0) } }
        let assertLetter = { [unowned self] (draft: MessageDraft, line: UInt) in
            try store.save(draft, of: currentSession)
            router.resetExpectations()
            testee.draftDidTap.send((id: "some answer", controller: WeakViewController()))
            wait(for: [router.showExpectation], timeout: 5)
            XCTAssertTrue(router.presented is CoreHostingController<ComposeMessageView>, line: line)
            XCTAssertEqual(router.calls.count, 0, line: line)
            closeWithoutDraft(router.presented)
            store.setOpen(false, "some answer")
        }

        // WHEN the phone does not have the talk
        try assertLetter(makeAnswer(to: "2"), #line)

        // WHEN somebody of the draft is not in the talk
        Conversation.make(from: .make(id: "42", participants: [.make(id: "2")], audience: ["2"], messages: [.make()]))
        try assertLetter(makeAnswer(to: "3"), #line)

        // WHEN it did not go out
        var failed = makeAnswer(to: "2")
        failed.isSendFailed = true
        try assertLetter(failed, #line)

        // WHEN the field would open with a newer one
        try store.save(makeAnswer(to: "2", id: "some newer answer", changedAt: Clock.now.addingTimeInterval(60)), of: currentSession)
        try assertLetter(makeAnswer(to: "2"), #line)
    }

    private func makeAnswer(to receiverID: String, id: String = "some answer", changedAt: Date = Clock.now) -> MessageDraft {
        .make(
            id: id,
            session: currentSession,
            kind: .reply,
            conversationID: "42",
            changedAt: changedAt,
            content: .init(recipients: [Recipient(id: receiverID, name: "some name", avatarURL: nil)], text: "some text")
        )
    }

    func test_drafts_whenTheAppChangesToAnotherAccount_shouldBeThoseOfThePersonOnThePage() throws {
        let store = try makeStoreWithDraft()
        let other = LoginSession.make(userID: "some other id")
        try store.save(.make(id: "some other draft", session: other), of: other)

        // WHEN for example the download at night uses another account
        environment.currentSession = other
        testee.deleteDraftDidTap.send("some other draft")
        testee.deleteDraftAlert.notifyCompletion(isConfirmed: true)
        drainMainQueue()

        // THEN
        XCTAssertEqual(testee.drafts.map(\.id), ["some id"])
        XCTAssertEqual(store.drafts(of: other).count, 1)
    }

    func test_deleteDraftDidTap_shouldAskFirst() throws {
        let store = try makeStoreWithDraft()

        // WHEN the person says no
        testee.deleteDraftDidTap.send("some id")
        XCTAssertEqual(testee.isShowingDeleteDraftDialog, true)
        testee.deleteDraftAlert.notifyCompletion(isConfirmed: false)
        // THEN
        XCTAssertEqual(store.drafts(of: currentSession).count, 1)

        // WHEN the person says yes
        testee.deleteDraftDidTap.send("some id")
        testee.deleteDraftAlert.notifyCompletion(isConfirmed: true)
        // THEN
        XCTAssertEqual(store.drafts(of: currentSession).count, 0)
    }

    func test_childView_shouldShowMessagesButNoDraftsAndNoButtons() throws {
        _ = try makeStoreWithDraft()
        XCTAssertEqual(testee.isReadOnly, false)

        currentSession = currentSession.childView(of: .make(id: "42"))
        environment.currentSession = currentSession
        _ = try makeStoreWithDraft()

        XCTAssertEqual(testee.isReadOnly, true)
        XCTAssertEqual(testee.messages.count, 1)
        XCTAssertEqual(testee.drafts, [])
        XCTAssertEqual(testee.emptyState.text, "")
    }

    func test_refresh_whenAMessageWaitsForAnAnswer_shouldAskForItAgain() throws {
        try openWithWaitingMessage()

        testee.refreshDidTrigger.send {}

        XCTAssertEqual(askedCount, 2)
    }

    func test_changeOfTheFilter_whenAMessageWaitsForAnAnswer_shouldAskForItAgain() throws {
        try openWithWaitingMessage()
        XCTAssertEqual(askedCount, 1)

        // WHEN
        testee.scopeDidChange.send(.sent)
        drainMainQueue()
        // THEN
        XCTAssertEqual(askedCount, 2)

        // WHEN it is the same one
        testee.scopeDidChange.send(.sent)
        drainMainQueue()
        // THEN
        XCTAssertEqual(askedCount, 2)

        // WHEN
        testee.courseDidChange.send(InboxCourse.save(.make(id: "42"), in: databaseClient))
        drainMainQueue()
        // THEN
        XCTAssertEqual(askedCount, 3)
    }

    private func openWithWaitingMessage() throws {
        let store = try makeStoreWithDraft()
        var draft = MessageDraft.make(id: "waiting", session: currentSession)
        draft.isSendFailed = true
        draft.lastSentAt = Date().addingTimeInterval(-90)
        draft.sentContent = draft.content
        draft.attempts = [SendAttempt(
            parameters: .init(subject: "", body: draft.content.text, recipientIDs: ["1"], bulkMessage: false),
            isAnswer: false,
            startedAt: Date().addingTimeInterval(-90)
        )]
        try store.save(draft, of: currentSession)
        let watcher = MessageDraftWatcher(store: store) { [weak self] _, _, _ in
            self?.askedCount += 1
            return Just([.notSent]).setFailureType(to: Error.self).eraseToAnyPublisher()
        }
        watcher.start(env: environment)
        waitUntil(5) { askedCount == 1 }
        drainMainQueue()
        testee = InboxViewModel(
            messageInteractor: mockInteractor,
            favouriteInteractor: messageInteractor,
            inboxSettingsInteractor: inboxSettingsInteractor,
            env: environment,
            draftStore: store,
            draftWatcher: watcher
        )
    }

    private func makeStoreWithDraft() throws -> MessageDraftStore {
        let root = workingDirectory.appendingPathComponent("InboxViewModelTests", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let store = MessageDraftStore(place: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
        // The router of a test keeps its pages, and the list does not show a draft that a page has open.
        addTeardownBlock { store.setOpen(false, "some id") }
        try store.save(.make(id: "some id", session: currentSession), of: currentSession)
        testee = InboxViewModel(
            messageInteractor: mockInteractor,
            favouriteInteractor: messageInteractor,
            inboxSettingsInteractor: inboxSettingsInteractor,
            env: environment,
            draftStore: store
        )
        return store
    }
}

private class InboxMessageInteractorMock: InboxMessageInteractor {

    var state = CurrentValueSubject<StoreState, Never>(.data)
    var messages: CurrentValueSubject<[InboxMessageListItem], Never>
    var courses: CurrentValueSubject<[InboxCourse], Never>
    var hasNextPage = CurrentValueSubject<Bool, Never>(true)
    var isParentApp: Bool = false

    private(set) var refreshCalled = false
    private(set) var loadNewestCount = 0
    var hasNewest = true
    private(set) var loadNextPageCalled = false
    private(set) var receivedContext: Context?
    private(set) var receivedScope: InboxMessageScope?
    private(set) var receivedMessageUpdate: (message: InboxMessageListItem, state: ConversationWorkflowState)?

    init(context: NSManagedObjectContext) {
        let message: InboxMessageListItem = context.insert()
        message.messageId = "D34DB33F"
        let course: InboxCourse = context.insert()
        course.courseId = "C0453"

        self.messages = .init([message])
        self.courses = .init([course])
    }

    func refresh() -> Future<Void, Never> {
        refreshCalled = true
        return mockFuture
    }

    func loadNewest(mayWrite: @escaping (@escaping (Bool) -> Void) -> Void) -> Future<Bool, Never> {
        loadNewestCount += 1
        return Future { [hasNewest] in $0(.success(hasNewest)) }
    }

    func setContext(_ context: Context?) -> Future<Void, Never> {
        receivedContext = context
        return mockFuture
    }

    func setScope(_ scope: InboxMessageScope) -> Future<Void, Never> {
        receivedScope = scope
        return mockFuture
    }

    func updateState(message: InboxMessageListItem, state: ConversationWorkflowState) -> Future<Void, Never> {
        receivedMessageUpdate = (message: message, state: state)
        return mockFuture
    }

    func loadNextPage() -> Future<Void, Never> {
        loadNextPageCalled = true
        return mockFuture
    }

    private var mockFuture: Future<Void, Never> {
        Future<Void, Never> { promise in
            promise(.success(()))
        }
    }
}
