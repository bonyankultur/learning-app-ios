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

class MessageDetailsViewModelTests: CoreTestCase {
    private var mockInteractor: MessageDetailsInteractorMock!
    private var mockStudentAccessInteractor: StudentAccessInteractorMock!
    var testee: MessageDetailsViewModel!

    override func setUp() {
        super.setUp()
        mockInteractor = MessageDetailsInteractorMock()
        mockStudentAccessInteractor = StudentAccessInteractorMock()
        testee = MessageDetailsViewModel(
            interactor: mockInteractor,
            studentAccessInteractor: mockStudentAccessInteractor,
            myID: "1",
            allowArchive: true,
            env: environment
        )
    }

    func testInteractorStateMappedToViewModel() {
        XCTAssertEqual(testee.state, mockInteractor.state.value)
        XCTAssertEqual(testee.subject, "Test")
        XCTAssertEqual(testee.messages.count, 1)
        XCTAssertFalse(testee.starred)
    }

    func testRefreshForwardedToInteractor() {
        let refreshCompleted = expectation(description: "refresh callback received")

        testee.refreshDidTrigger.send {
            refreshCompleted.fulfill()
        }

        waitForExpectations(timeout: 2)
        XCTAssertTrue(mockInteractor.refreshCalled)
    }

    func test_newsDidCome_shouldLoadAtOnce() {
        testee.newsDidCome.send {}
        XCTAssertEqual(mockInteractor.refreshCalled, true)
    }

    func test_refreshDidTrigger_shouldLeaveTheRingOfAPullItsTime() {
        testee.refreshDidTrigger.send {}
        XCTAssertEqual(mockInteractor.refreshCalled, false)
    }

    func test_idsOfOthersMessages_shouldLeaveOutTheOwnOnes() {
        mockInteractor.messages.send([
            .make(id: "7", authorID: "1", in: databaseClient),
            .make(id: "8", authorID: "2", in: databaseClient)
        ])

        XCTAssertEqual(testee.idsOfOthersMessages, ["8"])
    }

    func testStarredTap() {
        XCTAssertFalse(testee.starred)

        testee.starDidTap.send(true)

        XCTAssertEqual(mockInteractor.receivedStarred, true)
    }

    func testConversationMoreTapped() {
        let sourceView = UIViewController()

        testee.conversationMoreTapped(viewController: WeakViewController(sourceView))

        let sheet = router.presented as? BottomSheetPickerViewController
        XCTAssertNotNil(sheet)
        XCTAssertEqual(sheet?.actions.count, 6)
    }

    func testMessageMoreTapped() {
        let sourceView = UIViewController()

        testee.messageMoreTapped(message: .init(), viewController: WeakViewController(sourceView))

        let sheet = router.presented as? BottomSheetPickerViewController
        XCTAssertNotNil(sheet)
        XCTAssertEqual(sheet?.actions.count, 4)
    }

    func testMessageDeleteConfirmed() {
        let viewController = WeakViewController(UIViewController())
        testee.deleteConversationMessageDidTap.send((conversationId: "conversationId", messageId: "messageId", viewController: viewController))
        testee.confirmAlert.notifyCompletion(isConfirmed: true)

        XCTAssertTrue(mockInteractor.deleteMessageCalled)
    }

    func testMessageDeleteRejected() {
        let viewController = WeakViewController(UIViewController())
        testee.deleteConversationMessageDidTap.send((conversationId: "conversationId", messageId: "messageId", viewController: viewController))
        testee.confirmAlert.notifyCompletion(isConfirmed: false)

        XCTAssertFalse(mockInteractor.deleteMessageCalled)
    }

    func testConversationDeleteConfirmed() {
        let viewController = WeakViewController(UIViewController())
        testee.deleteConversationDidTap.send((conversationId: "conversationId", viewController: viewController))
        testee.confirmAlert.notifyCompletion(isConfirmed: true)

        XCTAssertTrue(mockInteractor.deleteConversationCalled)
    }

    func testConversationDeleteRejected() {
        let viewController = WeakViewController(UIViewController())
        testee.deleteConversationDidTap.send((conversationId: "conversationId", viewController: viewController))
        testee.confirmAlert.notifyCompletion(isConfirmed: false)

        XCTAssertFalse(mockInteractor.deleteConversationCalled)
    }

    func test_childView_shouldBeReadOnly() {
        XCTAssertEqual(testee.isReadOnly, false)
        XCTAssertEqual(testee.isReplyButtonVisible, true)

        environment.currentSession = currentSession.childView(of: .make(id: "42"))
        testee = MessageDetailsViewModel(
            interactor: mockInteractor,
            studentAccessInteractor: mockStudentAccessInteractor,
            myID: "42",
            allowArchive: true,
            env: environment
        )

        XCTAssertEqual(testee.isReadOnly, true)
        XCTAssertEqual(testee.isReplyButtonVisible, false)
        XCTAssertEqual(testee.messages.count, 1)
    }

    // MARK: - Answers on their way

    func test_answersOnTheirWay_shouldLookLikeAMessageAndOpenTheirDraft() throws {
        let root = workingDirectory.appendingPathComponent("MessageDetailsViewModelTests", isDirectory: true)
        let store = MessageDraftStore(place: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
            // The router of a test keeps its pages, and the list does not show a draft that a page has open.
            store.setOpen(false, "some id")
        }
        mockInteractor.conversation.send([.make(from: .make(id: "42"))])
        mockInteractor.userMap = ["1": .make(from: .make(id: "1", name: "own name"))]
        var draft = MessageDraft.make(
            id: "some id",
            session: currentSession,
            kind: .reply,
            conversationID: "42",
            content: .init(recipients: [.init(id: "2", name: "name 2", avatarURL: nil)], text: "some answer")
        )
        draft.isSendFailed = true
        try store.save(draft, of: currentSession)
        testee = MessageDetailsViewModel(
            interactor: mockInteractor,
            studentAccessInteractor: mockStudentAccessInteractor,
            myID: "1",
            allowArchive: true,
            env: environment,
            draftStore: store
        )

        // WHEN
        let answer = try XCTUnwrap(testee.answersOnTheirWay.first)
        let message = testee.message(for: answer)
        // THEN
        XCTAssertEqual(message.body, "some answer")
        XCTAssertEqual(message.date, "Not Sent")
        XCTAssertEqual(message.failedState, .notSent)
        XCTAssertEqual(message.avatarName, "own name")
        XCTAssertEqual(message.author, "own name to name 2")

        // WHEN
        addTeardownBlock { [unowned self] in closeWithoutDraft(router.presented) }
        testee.open(answer, from: WeakViewController())
        // THEN
        XCTAssertTrue(router.presented is CoreHostingController<ComposeMessageView>)
    }

    // MARK: - Files that did not arrive

    func test_leftOutFiles_shouldBeAtTheirMessageUntilThePersonRemovesThem() throws {
        let root = workingDirectory.appendingPathComponent("MessageDetailsViewModelTests", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let store = MessageDraftStore(place: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
        testee = MessageDetailsViewModel(
            interactor: mockInteractor,
            studentAccessInteractor: mockStudentAccessInteractor,
            myID: "1",
            allowArchive: true,
            env: environment,
            draftStore: store
        )
        let file = MessageDraft.Attachment(name: "name 1.txt", size: 7, mimeClass: nil, contentType: nil, isFromCanvas: true)
        let answer = APIConversation.make(
            id: "7",
            messages: [.make(id: "42", author_id: currentSession.userID, attachments: [])]
        )

        // WHEN another draft waits, and the server leaves a file out of a message
        try store.save(.make(session: currentSession), of: currentSession)
        var sent = file
        sent.id = "41"
        LeftOutFiles(draftID: "some id", attachments: [sent], owner: currentSession, store: store)
            .keep(after: answer, to: .init(subject: "some subject", body: "some text", recipientIDs: ["2"], attachmentIDs: ["41"], bulkMessage: false))
        waitUntil { testee.leftOutFiles.isEmpty == false }
        // THEN
        XCTAssertEqual(testee.leftOutFiles.keys.sorted(), ["42"])
        let files = try XCTUnwrap(testee.leftOutFiles["42"])
        XCTAssertEqual(files.text, "One file was not included: name 1.txt.")

        // WHEN
        testee.askToRemoveLeftOutFiles(files, from: WeakViewController(UIViewController()))
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        (alert.actions.last as? AlertAction)?.handler?(AlertAction())
        waitUntil { testee.leftOutFiles.isEmpty }
        // THEN
        XCTAssertEqual(store.drafts(of: currentSession).count, 1)
    }

    func testForward() {
        let viewController = WeakViewController(UIViewController())
        testee.forwardTapped(viewController: viewController)

        wait(for: [router.showExpectation], timeout: 1)
        let dialog = router.presented

        XCTAssertNotNil(dialog)
    }

    func testReply() {
        let viewController = WeakViewController(UIViewController())
        testee.replyTapped(message: mockInteractor.messages.value.first!, viewController: viewController)

        wait(for: [router.showExpectation], timeout: 1)
        let dialog = router.presented

        XCTAssertNotNil(dialog)
    }

    func testReplyAll() {
        let viewController = WeakViewController(UIViewController())
        let message: ConversationMessage = .make()
        testee.replyAllTapped(message: message, viewController: viewController)

        wait(for: [router.showExpectation], timeout: 1)
        let dialog = router.presented

        XCTAssertNotNil(dialog)
    }

    func testAttributedString() {
        let rawString = """
            Test String: https://instructure.com
            Another link: https://instructure.design
        """
        let attributedString = rawString.toAttributedStringWithLinks()
        XCTAssertEqual(rawString, String(attributedString.characters))
        var links: [URL] = []
        NSAttributedString(attributedString).enumerateAttribute(.link, in: NSRange(0..<rawString.count)) { value, _, _ in
            if let link = value as? URL {
                links.append(link)
            }
        }
        XCTAssertEqual(rawString, String(attributedString.characters))
        XCTAssertEqual(links.count, 2)
        XCTAssertEqual(links[0].absoluteString, "https://instructure.com")
        XCTAssertEqual(links[1].absoluteString, "https://instructure.design")
    }

    func test_attributedStringWithLinks_afterAnEmoji_shouldPutTheLinkOnItsOwnLetters() {
        let testee = "👩‍👩‍👧 some text 🎉 https://example.org/some".toAttributedStringWithLinks()

        let linked = testee.runs.filter { $0.link != nil }.map { String(testee[$0.range].characters) }
        XCTAssertEqual(linked, ["https://example.org/some"])
    }

    func test_messageMoreTapped_reply_presentComposeMessageView() {
        // Given
        let sourceView = UIViewController()
        // When
        testee.messageMoreTapped(
            message: ConversationMessage.make(),
            viewController: WeakViewController(
                sourceView
            )
        )
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let replyAction = sheet?.actions[0]
        replyAction?.action()
        wait(for: [router.showExpectation], timeout: 1)
        XCTAssertTrue(router.presented is CoreHostingController<ComposeMessageView>)
    }

    func test_messageMoreTapped_replyAll_presentComposeMessageView() {
        // Given
        let sourceView = UIViewController()
        // When
        testee.messageMoreTapped(
            message: ConversationMessage.make(),
            viewController: WeakViewController(
                sourceView
            )
        )
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let replyAction = sheet?.actions[1]
        replyAction?.action()
        wait(for: [router.showExpectation], timeout: 1)
        XCTAssertTrue(router.presented is CoreHostingController<ComposeMessageView>)
    }

    func test_messageMoreTapped_whenRestrictStudentAccessEnabled_replyAllAndDeleteNotShown() {
        // Given
        mockInteractor = MessageDetailsInteractorMock()
        mockStudentAccessInteractor.setRestricted(true)
        testee = MessageDetailsViewModel(
            interactor: mockInteractor,
            studentAccessInteractor: mockStudentAccessInteractor,
            myID: "1",
            allowArchive: true,
            env: environment
        )

        waitUntil {
            testee.isStudentAccessRestricted == true
        }

        let sourceView = UIViewController()

        // When
        testee.messageMoreTapped(
            message: ConversationMessage.make(),
            viewController: WeakViewController(sourceView)
        )

        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let actionTitles = sheet?.actions.map { $0.title } ?? []
        XCTAssertFalse(actionTitles.contains("Reply All"))
        XCTAssertFalse(actionTitles.contains("Delete Message"))
    }

    func test_messageMoreTapped_whenRestrictStudentAccessDisabled_replyAllAndDeleteShown() {
        // Given
        let sourceView = UIViewController()

        waitUntil {
            testee.isStudentAccessRestricted == false
        }

        // When
        testee.messageMoreTapped(
            message: ConversationMessage.make(),
            viewController: WeakViewController(sourceView)
        )

        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let actionTitles = sheet?.actions.map { $0.title } ?? []
        XCTAssertTrue(actionTitles.contains("Reply All"))
        XCTAssertTrue(actionTitles.contains("Delete Message"))
    }

    func test_messageMoreTapped_forward_presentComposeMessageView() {
        // Given
        let sourceView = UIViewController()
        // When
        testee.messageMoreTapped(
            message: ConversationMessage.make(),
            viewController: WeakViewController(
                sourceView
            )
        )
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let replyAction = sheet?.actions[2]
        replyAction?.action()
        wait(for: [router.showExpectation], timeout: 1)
        XCTAssertTrue(router.presented is CoreHostingController<ComposeMessageView>)
    }

    func test_messageMoreTapped_withCannotReplyIsTrue_numberOfActionsOnSheetMustBeTwo() {
        // Given
        let sourceView = UIViewController()
        // When
        mockInteractor.passConversationEvent(with: true)
        testee.messageMoreTapped(
            message: ConversationMessage.make(),
            viewController: WeakViewController(
                sourceView
            )
        )
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        XCTAssertEqual(sheet?.actions.count, 2)
    }

    func test_messageMoreTapped_delete_showAlert() {
        // Given
        let sourceView = UIViewController()
        // When
        testee.messageMoreTapped(
            message: ConversationMessage.make(),
            viewController: WeakViewController(
                sourceView
            )
        )
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let replyAction = sheet?.actions[3]
        replyAction?.action()
        wait(for: [router.showExpectation], timeout: 1)
        XCTAssertTrue(testee.isShowingCancelDialog)
    }

    func test_conversationMoreTapped_withCannotReplyIsTrue_numberOfActionsOnSheetMustBeFour() {
        // Given
        let sourceView = WeakViewController()
        // When
        mockInteractor.passConversationEvent(with: true)
        testee.conversationMoreTapped(viewController: sourceView)
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        XCTAssertEqual(sheet?.actions.count, 4)
    }

    func test_conversationMoreTapped_replyAll_presentComposeMessageView() {
        // Given
        let sourceView = WeakViewController()
        // When
        testee.conversationMoreTapped(viewController: sourceView)
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let replyAction = sheet?.actions[1]
        replyAction?.action()
        wait(for: [router.showExpectation], timeout: 0.3)
        XCTAssertTrue(router.presented is CoreHostingController<ComposeMessageView>)
    }

    func test_conversationMoreTapped_reply_presentComposeMessageView() {
        // Given
        let sourceView = WeakViewController()
        // When
        testee.conversationMoreTapped(viewController: sourceView)
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let replyAction = sheet?.actions[0]
        replyAction?.action()
        wait(for: [router.showExpectation], timeout: 0.3)
        XCTAssertTrue(router.presented is CoreHostingController<ComposeMessageView>)
    }

    func test_conversationMoreTapped_delete_showAlert() {
        // Given
        let sourceView = WeakViewController()
        // When
        testee.conversationMoreTapped(viewController: sourceView)
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let replyAction = sheet?.actions[5]
        replyAction?.action()
        wait(for: [router.showExpectation], timeout: 0.3)
        XCTAssertTrue(testee.isShowingCancelDialog)
    }

    func test_conversationMoreTapped_markAsRead_updateStateCalled() {
        // Given
        let sourceView = WeakViewController()
        // When
        testee.conversationMoreTapped(viewController: sourceView)
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let replyAction = sheet?.actions[3]
        replyAction?.action()
        wait(for: [router.showExpectation], timeout: 0.3)
        XCTAssertTrue(mockInteractor.updateStateCalled)
    }

    func test_conversationMoreTapped_archive_updateStateCalled() {
        // Given
        let sourceView = WeakViewController()
        // When
        testee.conversationMoreTapped(viewController: sourceView)
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let replyAction = sheet?.actions[4]
        replyAction?.action()
        wait(for: [router.showExpectation], timeout: 0.3)
        XCTAssertTrue(mockInteractor.updateStateCalled)
    }

    func test_conversationMoreTapped_forward_presentComposeMessageView() {
        // Given
        let sourceView = WeakViewController()
        // When
        testee.conversationMoreTapped(viewController: sourceView)
        // Then
        let sheet = router.presented as? BottomSheetPickerViewController
        let replyAction = sheet?.actions[2]
        replyAction?.action()
        wait(for: [router.showExpectation], timeout: 0.3)
        XCTAssertTrue(router.presented is CoreHostingController<ComposeMessageView>)
    }

}

private class MessageDetailsInteractorMock: MessageDetailsInteractor {

    var conversation: CurrentValueSubject<[Core.Conversation], Never>

    var state = CurrentValueSubject<StoreState, Never>(.data)
    var subject = CurrentValueSubject<String, Never>("Test")
    var messages: CurrentValueSubject<[ConversationMessage], Never>
    var starred = CurrentValueSubject<Bool, Never>(false)
    var userMap: [String: ConversationParticipant] = [:]

    private(set) var refreshCalled = false
    private(set) var receivedStarred: Bool?
    private(set) var updateStateCalled = false
    private(set) var deleteConversationCalled = false
    private(set) var deleteMessageCalled = false

    init() {
        self.messages = .init([ .make() ])
        self.conversation = CurrentValueSubject<[Core.Conversation], Never>([
            Conversation.make(from: .make(message_count: 1, messages: [ .make() ]))])

    }

    func refresh() -> Future<Void, Never> {
        refreshCalled = true
        return Future<Void, Never> { promise in
            promise(.success(()))
        }
    }

    func updateStarred(starred: Bool) -> Future<URLResponse?, Error> {
        receivedStarred = starred
        return mockFuture
    }

    func updateState(messageId: String, state: Core.ConversationWorkflowState) -> Future<URLResponse?, Error> {
        updateStateCalled = true
        return mockFuture
    }

    func deleteConversation(conversationId: String) -> Future<URLResponse?, Error> {
        deleteConversationCalled = true
        return mockFuture
    }

    func deleteConversationMessage(conversationId: String, messageId: String) -> Future<URLResponse?, Error> {
        deleteMessageCalled = true
        return mockFuture
    }

    private var mockFuture: Future<URLResponse?, Error> {
        Future<URLResponse?, Error> { promise in
            promise(.success(nil))
        }
    }

    func passConversationEvent(with cannotReply: Bool) {
        conversation.send(([
            Conversation.make(from: .make( message_count: 1, messages: [ .make() ], cannot_reply: cannotReply))]))
    }
}
