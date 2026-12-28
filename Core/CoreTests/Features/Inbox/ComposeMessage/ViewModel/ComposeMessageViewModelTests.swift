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

import Foundation
import TestsFoundation
import Combine
import CombineSchedulers
@testable import Core
import CoreData
import XCTest

class ComposeMessageViewModelTests: CoreTestCase {
    private var mockInteractor: ComposeMessageInteractorMock!
    private var recipientInteractorMock: RecipientInteractorMock!
    private var inboxSettingsInteractor: InboxSettingsInteractorMock!
    private var studentAccessInteractor: StudentAccessInteractorMock!
    var testee: ComposeMessageViewModel!
    private var subscriptions = Set<AnyCancellable>()
    private var successCount = 0

    override func setUp() {
        super.setUp()
        successCount = 0
        recipientInteractorMock = RecipientInteractorMock()
        mockInteractor = ComposeMessageInteractorMock()
        inboxSettingsInteractor = InboxSettingsInteractorMock()
        studentAccessInteractor = StudentAccessInteractorMock()
        testee = makeViewModel(options: .init(fromType: .new))
    }

    private func setupForReply() {
        let conversation: Conversation = .make()
        testee = makeViewModel(
            options: .init(fromType: .reply(conversation: conversation, message: nil))
        )
    }

    private func setupForReplyAll() {
        let conversation: Conversation = .make()
        testee = makeViewModel(
            options: .init(fromType: .replyAll(conversation: conversation, message: nil))
        )
    }

    private func setupForForward() {
        let conversation: Conversation = .make()
        testee = makeViewModel(
            options: .init(fromType: .forward(conversation: conversation, message: nil))
        )
    }

    func testValidationForSubject() {
        XCTAssertEqual(testee.sendButtonActive, false)
        testee.selectedContext = RecipientContext(course: Course.make())
        testee.didSelectRecipient.accept(Recipient(searchRecipient: .make()))
        testee.subject = "Test subject"
        testee.bodyText = "Test body"
        XCTAssertEqual(testee.sendButtonActive, true)
        testee.subject = ""
        XCTAssertEqual(testee.sendButtonActive, true)
    }

    func testValidationForBody() {
        XCTAssertEqual(testee.sendButtonActive, false)
        testee.selectedContext = RecipientContext(course: Course.make())
        testee.didSelectRecipient.accept(Recipient(searchRecipient: .make()))
        testee.subject = "Test subject"
        testee.bodyText = "Test body"
        XCTAssertEqual(testee.sendButtonActive, true)
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(mockInteractor.isCreateConversationCalled, true)
        XCTAssertEqual(mockInteractor.parameters?.body, "Test body")
    }

    func test_sendButtonActive_whenNothingIsWritten_shouldBeFalse() {
        testee.didSelectRecipient.accept(Recipient(searchRecipient: .make()))

        // WHEN there is no text
        // THEN
        XCTAssertEqual(testee.sendButtonActive, false)

        // WHEN there are only spaces and line breaks
        testee.bodyText = " \n\t "
        // THEN
        XCTAssertEqual(testee.sendButtonActive, false)

        // WHEN there is a file that is not uploaded yet
        mockInteractor.attachments.send([makeFile(isUploaded: false)])
        // THEN
        XCTAssertEqual(testee.sendButtonActive, false)

        // WHEN the file is uploaded
        mockInteractor.attachments.send([makeFile(isUploaded: true)])
        // THEN
        XCTAssertEqual(testee.sendButtonActive, true)
    }

    func test_sendButtonActive_whenTextIsOnlyTheSignature_shouldBeFalse() {
        testee.didSelectRecipient.accept(Recipient(searchRecipient: .make()))
        inboxSettingsInteractor.signature.send((true, "some signature"))
        waitUntil(5) { !testee.bodyText.isEmpty }
        XCTAssertEqual(testee.bodyText, "\n\n---\nsome signature")

        // WHEN the person has written nothing
        // THEN
        XCTAssertEqual(testee.sendButtonActive, false)

        // WHEN the person writes above the signature
        testee.bodyText = "some text" + testee.bodyText
        // THEN
        XCTAssertEqual(testee.sendButtonActive, true)
    }

    func test_sendButtonActive_whenMessageIsForwarded_shouldNeedOnlyAReceiver() {
        setupForForward()

        // WHEN there is no receiver
        // THEN
        XCTAssertEqual(testee.sendButtonActive, false)

        // WHEN there is a receiver and no text
        testee.didSelectRecipient.accept(Recipient(searchRecipient: .make()))
        // THEN
        XCTAssertEqual(testee.sendButtonActive, true)

        // WHEN a file is not uploaded yet
        mockInteractor.attachments.send([makeFile(isUploaded: false)])
        // THEN
        XCTAssertEqual(testee.sendButtonActive, false)
    }

    func test_sendButtonActive_whenReplyIncludesMessages_shouldNeedAText() {
        let conversation = Conversation.make()
        conversation.messages = [.make(from: .make(id: "7"))]
        let types: [ComposeMessageOptions.MessageType] = [
            .reply(conversation: conversation, message: nil),
            .replyAll(conversation: conversation, message: nil)
        ]

        for type in types {
            testee = makeViewModel(options: .init(fromType: type))
            testee.selectedRecipients.send([Recipient(searchRecipient: .make())])
            XCTAssertEqual(testee.includedMessages.count, 1)

            // WHEN there is no text
            // THEN
            XCTAssertEqual(testee.sendButtonActive, false)

            // WHEN there is a text
            testee.bodyText = "some text"
            // THEN
            XCTAssertEqual(testee.sendButtonActive, true)
        }
    }

    func test_body_whenMessageIsForwarded() {
        // Each message has a page of its own, as a page that has sent one asks the server first
        let openPage = {
            self.setupForForward()
            self.testee.selectedContext = RecipientContext(course: Course.make())
        }

        // WHEN there is no text
        openPage()
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(mockInteractor.parameters?.body, "[Forwarded message]")

        // WHEN there is only a file
        openPage()
        mockInteractor.attachments.send([makeFile(isUploaded: true)])
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(mockInteractor.parameters?.body, "[Forwarded message]")
        XCTAssertEqual(mockInteractor.parameters?.attachmentIDs, ["42"])

        // WHEN there is a text
        openPage()
        testee.bodyText = "some text"
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(mockInteractor.parameters?.body, "some text")

        // WHEN the app adds the signature
        inboxSettingsInteractor.signature.send((true, "some signature"))
        openPage()
        waitUntil(5) { !testee.bodyText.isEmpty }
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(mockInteractor.parameters?.body, "[Forwarded message]\n\n---\nsome signature")
    }

    func test_body_whenThereIsOnlyAFile_shouldNameTheFile() {
        let openPage = {
            self.testee = self.makeViewModel(options: .init(fromType: .new))
            self.testee.selectedContext = RecipientContext(course: Course.make())
        }
        mockInteractor.attachments.send([makeFile(isUploaded: true)])

        // WHEN there is no text
        openPage()
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(mockInteractor.parameters?.body, "[Attached file]")
        XCTAssertEqual(mockInteractor.parameters?.attachmentIDs, ["42"])

        // WHEN there are only spaces
        openPage()
        testee.bodyText = " \n "
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(mockInteractor.sendCount, 2)
        XCTAssertEqual(mockInteractor.parameters?.body, "[Attached file]")
        XCTAssertEqual(testee.bodyText, " \n ")

        // WHEN the app adds the signature
        inboxSettingsInteractor.signature.send((true, "some signature"))
        openPage()
        waitUntil(5) { !testee.bodyText.isEmpty }
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(mockInteractor.parameters?.body, "[Attached file]\n\n---\nsome signature")
    }

    // MARK: - Conversation without a course

    func test_reply_whenConversationHasNoCourse_shouldShowReceiversAndGoOut() {
        let conversation = Conversation.make(from: .make(id: "7", context_name: nil, context_code: nil))
        let types: [ComposeMessageOptions.MessageType] = [
            .reply(conversation: conversation, message: nil),
            .replyAll(conversation: conversation, message: nil)
        ]

        for type in types {
            mockInteractor.isAddConversationMessageCalled = false
            testee = makeViewModel(options: .init(fromType: type))
            testee.bodyText = "some text"

            XCTAssertNil(testee.selectedContext)
            XCTAssertEqual(testee.alwaysShowRecipients, true)
            XCTAssertEqual(testee.isCourseVisible, false)
            XCTAssertEqual(testee.recipients.flatMap(\.ids), ["1"])
            XCTAssertEqual(testee.sendButtonActive, true)

            testee.didTapSend.accept(WeakViewController())

            XCTAssertEqual(mockInteractor.isAddConversationMessageCalled, true)
            XCTAssertEqual(mockInteractor.parameters?.conversationID, "7")
            XCTAssertEqual(mockInteractor.parameters?.recipientIDs, ["1"])
            XCTAssertNil(mockInteractor.parameters?.context)
        }
    }

    func test_reply_whenConversationHasNoCourse_shouldSendTheRightRequest() throws {
        let conversation = Conversation.make(from: .make(id: "7", context_name: nil, context_code: nil))
        conversation.messages = [.make(from: .make(id: "42", author_id: "1"))]
        var sent: URLRequest?
        let request = PostAddMessageRequest(conversationID: "7", body: nil)
        api.mock(request) {
            sent = $0
            return (APIConversation.make(id: "7"), nil, nil)
        }
        testee = makeViewModel(
            options: .init(fromType: .reply(conversation: conversation, message: nil)),
            interactor: ComposeMessageInteractorLive(env: environment, batchId: "some batch", uploadManager: uploadManager)
        )
        testee.bodyText = "some text"

        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { sent != nil }

        XCTAssertEqual(sent?.url?.path, "/api/v1/conversations/7/add_message")
        let data = try XCTUnwrap(sent?.httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(body["body"] as? String, "some text")
        XCTAssertEqual(body["recipients"] as? [String], ["1"])
        XCTAssertEqual(body["included_messages"] as? [String], ["42"])
        XCTAssertNil(body["context_code"])
    }

    func test_reply_shouldNotGiveAnOlderMessageToSomebodyWhomItsWriterLeftOut() {
        let conversation = Conversation.make(from: .make(
            participants: [.make(id: "1"), .make(id: "4")],
            audience: ["1", "4"],
            messages: [
                .make(id: "42", created_at: Date.make(year: 2025, month: 9, day: 20), author_id: "1", participating_user_ids: ["1", "7"]),
                .make(id: "41", created_at: Date.make(year: 2025, month: 9, day: 15), author_id: "7", participating_user_ids: ["1", "4", "7"])
            ]
        ))
        testee = makeViewModel(options: .init(fromType: .replyAll(conversation: conversation)))
        testee.bodyText = "some text"

        // WHEN both get the answer
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(mockInteractor.parameters?.recipientIDs.sorted(), ["1", "4"])
        XCTAssertEqual(mockInteractor.parameters?.includedMessages, ["41"])

        // WHEN only those get it who have both messages
        testee = makeViewModel(options: .init(fromType: .reply(conversation: conversation)))
        testee.bodyText = "some text"
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(mockInteractor.parameters?.recipientIDs, ["1"])
        XCTAssertEqual(Set(mockInteractor.parameters?.includedMessages ?? []), ["41", "42"])
    }

    func test_reply_whenConversationHasNoCourseAndCanvasRefuses_shouldTellThePerson() {
        mockInteractor.isSuccessfulMockFuture = false
        let conversation = Conversation.make(from: .make(context_name: nil, context_code: nil))
        testee = makeViewModel(options: .init(fromType: .reply(conversation: conversation, message: nil)))
        testee.bodyText = "some text"

        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isShowingErrorDialog }

        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(testee.bodyText, "some text")
    }

    func test_forward_whenConversationHasNoCourse_shouldGoOutAfterTheChoiceOfOne() {
        let conversation = Conversation.make(from: .make(id: "7", context_name: nil, context_code: nil))
        testee = makeViewModel(options: .init(fromType: .forward(conversation: conversation, message: nil)))
        XCTAssertEqual(testee.isContextDisabled, false)
        XCTAssertEqual(testee.isCourseVisible, true)
        XCTAssertEqual(testee.alwaysShowRecipients, false)

        testee.courseDidSelect(selectedContext: .init(course: .make()), viewController: WeakViewController(UIViewController()))
        testee.didSelectRecipient.accept(Recipient(searchRecipient: .make()))
        XCTAssertEqual(testee.sendButtonActive, true)
        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(mockInteractor.isCreateConversationCalled, true)
        XCTAssertEqual(mockInteractor.parameters?.context, .course("1"))
    }

    func testValidationForRecipients() {
        XCTAssertEqual(testee.sendButtonActive, false)
        testee.selectedContext = RecipientContext(course: Course.make())
        let recipient = Recipient(searchRecipient: SearchRecipient.make())
        testee.didSelectRecipient.accept(Recipient(searchRecipient: .make()))
        testee.subject = "Test subject"
        testee.bodyText = "Test body"
        XCTAssertEqual(testee.sendButtonActive, true)
        testee.didRemoveRecipient.accept(recipient)
        print(testee.recipients)
        XCTAssertEqual(testee.sendButtonActive, false)
    }

    func testSuccessfulNewSend() {
        testee.selectedContext = RecipientContext(course: Course.make())
        let sourceView = UIViewController()
        XCTAssertEqual(mockInteractor.isCreateConversationCalled, false)
        testee.didTapSend.accept(WeakViewController(sourceView))
        XCTAssertEqual(mockInteractor.isCreateConversationCalled, true)
    }

    func testBulkMessageIsTrueWhenRestrictedAndTeacherApp() {
        // Given
        AppEnvironment.shared.app = .teacher
        studentAccessInteractor.setRestricted(true)
        testee.selectedContext = RecipientContext(course: Course.make())

        waitUntil {
            testee.isBulkMessagingEnforcedBasedOnStudentAccessRestriction == true
        }

        // When
        testee.didTapSend.accept(WeakViewController())

        // Then
        XCTAssertEqual(mockInteractor.parameters?.bulkMessage, true, "bulkMessage should be true when restricted is true and app is teacher")
    }

    func testBulkMessageIsFalseWhenRestrictedIsFalseAndTeacherApp() {
        // Given
        AppEnvironment.shared.app = .teacher
        studentAccessInteractor.setRestricted(false)
        testee.selectedContext = RecipientContext(course: Course.make())

        waitUntil {
            testee.isBulkMessagingEnforcedBasedOnStudentAccessRestriction == false
        }

        // When
        testee.didTapSend.accept(WeakViewController())

        // Then
        XCTAssertEqual(mockInteractor.parameters?.bulkMessage, false, "bulkMessage should be false when restricted is false even if app is teacher")
    }

    func testBulkMessageIsFalseWhenRestrictedIsTrueAndAppIsNotTeacher() {
        // Given
        AppEnvironment.shared.app = .student // Example of a non-teacher app environment
        studentAccessInteractor.setRestricted(true)
        testee.selectedContext = RecipientContext(course: Course.make())

        waitUntil {
            testee.isBulkMessagingEnforcedBasedOnStudentAccessRestriction == true
        }

        // When
        testee.didTapSend.accept(WeakViewController())

        // Then
        XCTAssertEqual(mockInteractor.parameters?.bulkMessage, false, "bulkMessage should be false when restricted is true but app is not teacher")
    }

    func testBulkMessageIsFalseWhenRestrictedIsFalseAndAppIsNotTeacher() {
        // Given
        AppEnvironment.shared.app = .student // Example of a non-teacher app environment
        studentAccessInteractor.setRestricted(false)
        testee.selectedContext = RecipientContext(course: Course.make())

        waitUntil {
            testee.isBulkMessagingEnforcedBasedOnStudentAccessRestriction == false
        }

        // When
        testee.didTapSend.accept(WeakViewController())

        // Then
        XCTAssertEqual(mockInteractor.parameters?.bulkMessage, false, "bulkMessage should be false when restricted is false and app is not teacher")
    }

    func testSuccessfulReplySend() {
        setupForReply()
        testee.selectedContext = RecipientContext(course: Course.make())
        let sourceView = UIViewController()
        XCTAssertEqual(mockInteractor.isAddConversationMessageCalled, false)
        testee.didTapSend.accept(WeakViewController(sourceView))
        XCTAssertEqual(mockInteractor.isAddConversationMessageCalled, true)
    }

    func testSuccessfulReplyAllSend() {
        setupForReplyAll()
        testee.selectedContext = RecipientContext(course: Course.make())
        let sourceView = UIViewController()
        XCTAssertEqual(mockInteractor.isAddConversationMessageCalled, false)
        testee.didTapSend.accept(WeakViewController(sourceView))
        XCTAssertEqual(mockInteractor.isAddConversationMessageCalled, true)
    }

    func testSuccessfulForwardSend() {
        setupForForward()
        testee.selectedContext = RecipientContext(course: Course.make())

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(mockInteractor.isCreateConversationCalled, true)
        XCTAssertEqual(mockInteractor.isAddConversationMessageCalled, false)
    }

    func test_forward_shouldSendTheRightRequest() throws {
        let conversation = Conversation.make(from: .make(id: "7", subject: "some subject", context_code: "course_100"))
        conversation.messages = [
            .make(from: .make(id: "42", author_id: "1")),
            .make(from: .make(id: "43", author_id: "2"))
        ]
        var sent: URLRequest?
        api.mock(PostConversationRequest(body: nil)) {
            sent = $0
            return ([APIConversation.make(id: "8")], nil, nil)
        }
        var isOldConversationAsked = false
        api.mock(PostAddMessageRequest(conversationID: "7", body: nil)) { _ in
            isOldConversationAsked = true
            return (nil, nil, nil)
        }
        testee = makeViewModel(
            options: .init(fromType: .forward(conversation: conversation, message: nil)),
            interactor: ComposeMessageInteractorLive(env: environment, batchId: "some batch", uploadManager: uploadManager)
        )
        testee.selectedRecipients.send([Recipient(id: "3", name: "some name", avatarURL: nil)])

        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { sent != nil }

        XCTAssertEqual(sent?.url?.path, "/api/v1/conversations")
        let data = try XCTUnwrap(sent?.httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(body["recipients"] as? [String], ["3"])
        XCTAssertEqual(body["group_conversation"] as? Bool, true)
        XCTAssertEqual(body["context_code"] as? String, "course_100")
        XCTAssertEqual(body["subject"] as? String, "Fw: some subject")
        XCTAssertEqual(body["body"] as? String, "[Forwarded message]")
        XCTAssertEqual(body["forwarded_message_ids"] as? [String], ["42", "43"])
        XCTAssertEqual(isOldConversationAsked, false)
    }

    func test_forward_whenCanvasRefuses_shouldTellThePerson() {
        mockInteractor.isSuccessfulMockFuture = false
        setupForForward()
        testee.bodyText = "some text"

        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isShowingErrorDialog }

        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(testee.bodyText, "some text")
    }

    func testFailedSend() {
        // Given
        mockInteractor.isSuccessfulMockFuture = false
        testee.selectedContext = RecipientContext(course: Course.make())
        let sourceView = UIViewController()
        // When
        testee.didTapSend.accept(WeakViewController(sourceView))
        let showExpectation = expectation(description: "Show Error Alert")
        // Then
        testee.$isShowingErrorDialog
            .dropFirst() // Escape the initial event and wait the second (real) one
            .sink { value in
                XCTAssertEqual(self.testee.state, .data)
                XCTAssertTrue(value)

                showExpectation.fulfill()
            }.store(in: &subscriptions)

        wait(for: [showExpectation], timeout: 5)
    }

    func test_retrySendingMail_success_dismissViewIsCalled_AND_didSendMailIsCalled() {
        // Given
        mockInteractor.isSuccessfulMockFuture = true
        testee.selectedContext = RecipientContext(course: Course.make())
        let sourceView = WeakViewController()
        // When
        testee.didTapRetry.accept(sourceView)
        testee.errorAlert.notifyCompletion(isConfirmed: true)
        // Then
        XCTAssertEqual(self.testee.state, .loading)
        wait(for: [router.dismissExpectation], timeout: 5)
        XCTAssertEqual(self.testee.state, .data)
    }

    // MARK: - Line after sending

    func test_send_shouldShowTheLineOnlyAfterTheAnswerOfTheServer() {
        let conversation = Conversation.make()
        let types: [ComposeMessageOptions.MessageType] = [
            .new,
            .reply(conversation: conversation, message: nil),
            .forward(conversation: conversation, message: nil)
        ]

        for type in types {
            var hapticsCount = 0
            testee = makeViewModel(options: .init(fromType: type), playSuccess: { hapticsCount += 1 })
            let page = SnackBarPage()
            let composer = PresentedPage(over: page)
            mockInteractor.isAnswerHeld = true

            // WHEN the message is on its way
            testee.didTapSend.accept(WeakViewController(composer))
            drainMainQueue()
            // THEN
            XCTAssertNil(page.snackBarViewModel.visibleSnack)
            XCTAssertEqual(hapticsCount, 0)

            // WHEN the server has it
            mockInteractor.answer?()
            waitUntil(5) { page.snackBarViewModel.visibleSnack != nil }
            // THEN
            XCTAssertEqual(page.snackBarViewModel.visibleSnack, "Message sent")
            XCTAssertEqual(hapticsCount, 1)
            XCTAssertEqual(router.dismissed, composer)
        }
    }

    func test_send_whenServerRefuses_shouldShowNoLine() {
        var hapticsCount = 0
        testee = makeViewModel(options: .init(fromType: .new), playSuccess: { hapticsCount += 1 })
        let page = SnackBarPage()
        let composer = PresentedPage(over: page)
        mockInteractor.isSuccessfulMockFuture = false

        testee.didTapSend.accept(WeakViewController(composer))
        waitUntil(5) { testee.isShowingErrorDialog }

        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertNil(page.snackBarViewModel.visibleSnack)
        XCTAssertEqual(hapticsCount, 0)
        XCTAssertNil(router.dismissed)
    }

    func test_addFiles_addTwoFilesWithNotExceedSize() {
        // Given
        let firstFile = FileStub.createTemporaryFile(with: 1024)! // 1 KB of zeroed bytes
        let secondFile = FileStub.createTemporaryFile(with: 2024)! // 2 KB of zeroed bytes
        // When
        testee.addFiles(urls: [firstFile, secondFile])
        // Then
        XCTAssertEqual(mockInteractor.numberOfCallingAddFile.count, 2)
    }

    func testShowCourseSelector() {
        let sourceView = UIViewController()
        let viewController = WeakViewController(sourceView)
        testee.courseSelectButtonDidTap(viewController: viewController)
        wait(for: [router.showExpectation], timeout: 1)

        testee.didSelectRecipient.accept(Recipient(searchRecipient: .make()))
        XCTAssertEqual(testee.selectedRecipients.value.count, 1)

        testee.courseDidSelect(selectedContext: .init(course: .make()), viewController: viewController)

        XCTAssertEqual(testee.selectedRecipients.value.count, 0)
    }

    func testShowRecipientSelector() {
        let sourceView = UIViewController()
        let viewController = WeakViewController(sourceView)
        testee.selectedContext = RecipientContext(course: Course.make())
        testee.addRecipientButtonDidTap(viewController: viewController)

        wait(for: [router.showExpectation], timeout: 1)
        XCTAssertNotNil(router.presented)
    }

    func testReplyMessageValues() {
        let message1: ConversationMessage = .make(from: .make(id: "1", created_at: Date.now))
        let message2: ConversationMessage = .make(from: .make(id: "2", created_at: Date.now + 2))
        let message3: ConversationMessage = .make(from: .make(id: "3", created_at: Date.now + 3))
        let conversation: Conversation = .make()
        conversation.messages = [message1, message2, message3]
        conversation.subject = "Test subject"
        testee = makeViewModel(
            options: .init(fromType: .reply(conversation: conversation, message: message2))
        )

        XCTAssertEqual(testee.subject, "Test subject")
        XCTAssertEqual(testee.selectedContext?.name, conversation.contextName)
        XCTAssertEqual(testee.recipients.first?.ids.first, message2.authorID)
        XCTAssertEqual(testee.includedMessages, [message1, message2])
    }

    func testReplyConversationValues() {
        let message1: ConversationMessage = .make(from: .make(id: "1", created_at: Date.now))
        let message2: ConversationMessage = .make(from: .make(id: "2", created_at: Date.now + 2))
        let message3: ConversationMessage = .make(from: .make(id: "3", created_at: Date.now + 3))
        let conversation: Conversation = .make()
        conversation.messages = [message1, message2, message3]
        conversation.subject = "Test subject"
        testee = makeViewModel(
            options: .init(fromType: .reply(conversation: conversation, message: nil))
        )
        XCTAssertEqual(testee.subject, "Test subject")
        XCTAssertEqual(testee.selectedContext?.name, conversation.contextName)
        XCTAssertEqual(testee.recipients.flatMap(\.ids).count, 1)
        XCTAssertEqual(testee.recipients.first?.ids.first, message3.authorID)
        XCTAssertEqual(testee.includedMessages, [message1])
    }

    func testReplyAllMessageValues() {
        let message1: ConversationMessage = .make(from: .make(id: "1", created_at: Date.now))
        let message2: ConversationMessage = .make(from: .make(id: "2", created_at: Date.now + 2))
        let message3: ConversationMessage = .make(from: .make(id: "3", created_at: Date.now + 3))
        let conversation: Conversation = .make()
        conversation.messages = [message1, message2, message3]
        conversation.subject = "Test subject"
        testee = makeViewModel(
            options: .init(fromType: .replyAll(conversation: conversation, message: nil))
        )
        XCTAssertEqual(testee.subject, "Test subject")
        XCTAssertEqual(testee.selectedContext?.name, conversation.contextName)
        XCTAssertEqual(testee.recipients.flatMap { $0.ids }, conversation.participants.map { $0.id })
        XCTAssertEqual(testee.includedMessages, [message1, message2, message3])
    }

    func testReplyAllConversationValues() {
        let message1: ConversationMessage = .make(from: .make(id: "1", created_at: Date.now))
        let message2: ConversationMessage = .make(from: .make(id: "2", created_at: Date.now + 2))
        let message3: ConversationMessage = .make(from: .make(id: "3", created_at: Date.now + 3))
        let conversation: Conversation = .make()
        conversation.messages = [message1, message2, message3]
        conversation.subject = "Test subject"
        testee = makeViewModel(
            options: .init(fromType: .replyAll(conversation: conversation, message: nil))
        )

        XCTAssertEqual(testee.subject, "Test subject")
        XCTAssertEqual(testee.selectedContext?.name, conversation.contextName)
        XCTAssertEqual(testee.recipients.flatMap { $0.ids }, conversation.participants.map { $0.id })
        XCTAssertEqual(testee.includedMessages, [message1, message2, message3])
    }

    func testForwardMessageValues() {
        let message1: ConversationMessage = .make(from: .make(id: "1", created_at: Date.now))
        let message2: ConversationMessage = .make(from: .make(id: "2", created_at: Date.now + 2))
        let message3: ConversationMessage = .make(from: .make(id: "3", created_at: Date.now + 3))
        let conversation: Conversation = .make()
        conversation.messages = [message1, message2, message3]
        conversation.subject = "Test subject"
        testee = makeViewModel(
            options: .init(fromType: .forward(conversation: conversation, message: message2))
        )

        XCTAssertEqual(testee.subject, "Fw: Test subject")
        XCTAssertEqual(testee.selectedContext?.name, conversation.contextName)
        XCTAssertEqual(testee.recipients.count, 0)
        XCTAssertEqual(testee.includedMessages, [message2])
    }

    func testForwardConversationValues() {
        let message1: ConversationMessage = .make(from: .make(id: "1", created_at: Date.now))
        let message2: ConversationMessage = .make(from: .make(id: "2", created_at: Date.now + 2))
        let message3: ConversationMessage = .make(from: .make(id: "3", created_at: Date.now + 3))
        let conversation: Conversation = .make()
        conversation.messages = [message1, message2, message3]
        conversation.subject = "Test subject"
        testee = makeViewModel(
            options: .init(fromType: .forward(conversation: conversation, message: nil))
        )
        XCTAssertEqual(testee.subject, "Fw: Test subject")
        XCTAssertEqual(testee.selectedContext?.name, conversation.contextName)
        XCTAssertEqual(testee.recipients.count, 0)
        XCTAssertEqual(testee.includedMessages, [message1, message2, message3])
    }

    func testAttachmentButton() {
        let sourceView = UIViewController()
        let viewController = WeakViewController(sourceView)
        testee.attachmentButtonDidTap(viewController: viewController)
        wait(for: [router.showExpectation], timeout: 1)

        let presented = router.presented as? BottomSheetPickerViewController
        XCTAssertNotNil(presented)
    }

    func testAttachmentOptionsDialog() {
        let sourceView = UIViewController()
        let viewController = WeakViewController(sourceView)
        testee.attachmentButtonDidTap(viewController: viewController)

        let presented = router.presented as? BottomSheetPickerViewController
        XCTAssertNotNil(presented)

        testee.isImagePickerVisible = false
        testee.isTakePhotoVisible = false
        testee.isFilePickerVisible = false
        testee.isAudioRecordVisible = false
        XCTAssertEqual(presented?.actions.count, 5)

        let uploadFileAction = presented?.actions[0]
        let uploadPhotoAction = presented?.actions[1]
        let takePhotoAction = presented?.actions[2]
        let recordAudioAction = presented?.actions[3]
        let selectFileAction = presented?.actions[4]

        XCTAssertEqual(uploadFileAction?.title, String(localized: "Upload file", bundle: .core))
        XCTAssertEqual(uploadFileAction?.image, .documentLine)
        uploadFileAction?.action()
        XCTAssertTrue(testee.isFilePickerVisible)
        XCTAssertFalse(testee.isImagePickerVisible)
        XCTAssertFalse(testee.isTakePhotoVisible)
        XCTAssertFalse(testee.isAudioRecordVisible)

        XCTAssertEqual(uploadPhotoAction?.title, String(localized: "Upload photo", bundle: .core))
        XCTAssertEqual(uploadPhotoAction?.image, .imageLine)
        uploadPhotoAction?.action()
        XCTAssertTrue(testee.isFilePickerVisible)
        XCTAssertTrue(testee.isImagePickerVisible)
        XCTAssertFalse(testee.isTakePhotoVisible)
        XCTAssertFalse(testee.isAudioRecordVisible)

        XCTAssertEqual(takePhotoAction?.title, String(localized: "Take photo", bundle: .core))
        XCTAssertEqual(takePhotoAction?.image, .cameraLine)

        XCTAssertEqual(recordAudioAction?.title, String(localized: "Record audio", bundle: .core))
        XCTAssertEqual(recordAudioAction?.image, .audioLine)

        XCTAssertEqual(selectFileAction?.title, String(localized: "Attach from Canvas files", bundle: .core))
        XCTAssertEqual(selectFileAction?.image, .folderLine)
        selectFileAction?.action()

        wait(for: [router.showExpectation], timeout: 1)

        let presentedFilePicker = router.presented as? CoreHostingController<FilePickerView>
        XCTAssertNotNil(presentedFilePicker)
    }

    func testIncludedMessagesExpansion() {
        let message1: ConversationMessage = .make(from: .make(id: "1", created_at: Date.now))
        let message2: ConversationMessage = .make(from: .make(id: "2", created_at: Date.now + 2))
        let message3: ConversationMessage = .make(from: .make(id: "3", created_at: Date.now + 3))
        let conversation: Conversation = .make()
        conversation.messages = [message1, message2, message3]
        conversation.subject = "Test subject"
        testee = makeViewModel(
            options: .init(fromType: .forward(conversation: conversation, message: nil))
        )

        XCTAssertTrue(testee.expandedIncludedMessageIds.isEmpty)

        testee.toggleMessageExpand(message: message2)
        XCTAssertEqual(testee.expandedIncludedMessageIds.count, 1)
        XCTAssertEqual(testee.expandedIncludedMessageIds.first, message2.id)

        testee.toggleMessageExpand(message: message2)
        XCTAssertEqual(testee.expandedIncludedMessageIds.count, 0)
    }

    func testAttachmentWithURLSelected() {
        testee.isImagePickerVisible = true
        testee.isTakePhotoVisible = true
        testee.isFilePickerVisible = true
        testee.isAudioRecordVisible = true
        testee.addFile(url: URL(string: "https://instructure.com")!)

        XCTAssertFalse(testee.isImagePickerVisible)
        XCTAssertFalse(testee.isTakePhotoVisible)
        XCTAssertFalse(testee.isFilePickerVisible)
        XCTAssertFalse(testee.isAudioRecordVisible)
        XCTAssertEqual(mockInteractor.numberOfCallingAddFile.count, 1)
    }

    func testAttachmentWithFileSelected() {
        testee.addFile(file: File.make())

        XCTAssertTrue(mockInteractor.isAddFileWithFileCalled)
    }

    func test_getRecipients_showRecipientsViewWhichHasFourItems() throws {
        // Given
        let viewController = WeakViewController(UIViewController())
        let context = RecipientContext(course: Course.make())
        testee.textRecipientSearch = "Can"
        // When
        testee.courseDidSelect(selectedContext: context, viewController: viewController)
        // Then
        XCTAssertEqual(testee.searchedRecipients.count, 4)
        XCTAssertTrue(testee.showSearchRecipientsView)
    }

    func test_getRecipients_forwardMessage_showRecipientsViewWhichHasTwoItems() throws {
        // Given
        let context = RecipientContext(course: Course.make())
        let messageField: DefaultMessageFieldContents = .init(
            selectedContext: context,
            selectedRecipients: [
                ReceiptStub.recipients[0],
                ReceiptStub.recipients[1]
            ],
            subjectText: "Subject Text Test",
            bodyText: "bodyText",
            individualSend: true
        )
        testee = makeViewModel(
            options: ComposeMessageOptions(
                disabledFields: .init(),
                fieldsContents: messageField,
                messageType: .forward(
                    conversation: Conversation.make(),
                    message: nil
                ),
                extras: .init()
            )
        )
        testee.selectedRecipients.send([ReceiptStub.recipients[0], ReceiptStub.recipients[1]])
        testee.textRecipientSearch = "Can"
        // Then
        XCTAssertEqual(testee.searchedRecipients.count, 2)
        XCTAssertTrue(testee.showSearchRecipientsView)
    }

    func test_getRecipients_contextIsNill_hideRecipientsVieAndSearchedRecipientIsEmpty() {
        // Given
        let viewController = WeakViewController(UIViewController())
        testee.textRecipientSearch = "Can"

        // When
        testee.courseDidSelect(selectedContext: nil, viewController: viewController)

        // Then
        XCTAssertTrue(testee.searchedRecipients.isEmpty)
        XCTAssertFalse(testee.showSearchRecipientsView)
    }

    func test_bindSearchRecipients_hideSearchRecipientsViewWhenCharctersLessThanThree() {
        // Given
        let viewController = WeakViewController(UIViewController())
        let context = RecipientContext(course: Course.make())
        testee.textRecipientSearch = "Ca"

        // When
        testee.courseDidSelect(selectedContext: context, viewController: viewController)

        // Then
        XCTAssertTrue(testee.searchedRecipients.isEmpty)
        XCTAssertFalse(testee.showSearchRecipientsView)
    }

    func test_didSelectRecipient_deleteTheSelectRecipient_andCountOfSearchRecipientIsZero() {
        // Given
        let viewController = WeakViewController(UIViewController())
        let context = RecipientContext(course: Course.make())
        testee.textRecipientSearch = "ios"
        // When
        testee.courseDidSelect(selectedContext: context, viewController: viewController)
        testee.didSelectRecipient.accept(ReceiptStub.recipients.last!)
        // Then
        XCTAssertEqual(testee.searchedRecipients.count, 0)
    }

    func test_didRemoveRecipient_addRecipientToSearchRecipientsAgain() {
        // Given
        let viewController = WeakViewController(UIViewController())
        let context = RecipientContext(course: Course.make())
        testee.textRecipientSearch = "ios"
        // When
        testee.courseDidSelect(selectedContext: context, viewController: viewController)
        testee.didSelectRecipient.accept(ReceiptStub.recipients.last!)
        testee.didRemoveRecipient.accept(ReceiptStub.recipients.last!)
        // Then
        XCTAssertEqual(testee.searchedRecipients.count, 1)
    }

    func test_didTapCancel_didNotApplyChanges_dimissView() {
        // Given
        let viewController = WeakViewController(UIViewController())
        // When
        testee.didTapCancel.accept(viewController)
        // Then
        wait(for: [router.dismissExpectation], timeout: 1)
    }
    func test_didTapCancel_didApplyChanges_showConfirmationAlert() {
        // Given
        let viewController = WeakViewController(UIViewController())
        // When
        testee.bodyText = "New Body is here"
        testee.didTapCancel.accept(viewController)
        // Then
        XCTAssertTrue(testee.isShowingCancelDialog)
    }

    func test_didTapRetryFile_shouldUploadTheFileAgain() {
        testee.didTapRetryFile.accept(makeFile(isUploaded: false))

        XCTAssertEqual(mockInteractor.isRetryCalled, true)
    }

    // MARK: - One message to each

    func test_sendIndividual_whenAReceiverIsAdded_shouldStayAsThePersonHasChosen() {
        testee.didSelectRecipient.accept(Recipient(id: "1", name: "name 1", avatarURL: nil))
        testee.sendIndividual = true

        // WHEN
        testee.didSelectRecipient.accept(Recipient(id: "2", name: "name 2", avatarURL: nil))
        // THEN
        XCTAssertEqual(testee.sendIndividual, true)

        // WHEN there are too many for one conversation, and then not any more
        let many = Recipient(ids: (10...200).map { "\($0)" }, name: "some name", avatarURL: nil)
        testee.sendIndividual = false
        testee.didSelectRecipient.accept(many)
        XCTAssertEqual(testee.sendIndividual, true)
        testee.didRemoveRecipient.accept(many)
        // THEN
        XCTAssertEqual(testee.sendIndividual, false)
    }

    // MARK: - Never two times

    func test_noAnswer_whenServerHasTheMessage_shouldCloseWithoutAQuestion() {
        mockInteractor.outcomes = [.sent]

        sendWithoutAnswer()

        XCTAssertEqual(mockInteractor.sendCount, 1)
        XCTAssertEqual(testee.isShowingNoAnswerAlert, false)
        XCTAssertEqual(testee.isShowingErrorDialog, false)
        wait(for: [router.dismissExpectation], timeout: 5)
    }

    func test_noAnswer_whenServerDoesNotHaveTheMessage_shouldAskThePersonToWait() {
        mockInteractor.outcomes = [.notSent]

        // WHEN
        sendWithoutAnswer()
        // THEN
        XCTAssertEqual(testee.isShowingNoAnswerAlert, true)
        XCTAssertEqual(testee.isShowingErrorDialog, false)
        XCTAssertEqual(testee.state, .data)
        XCTAssertEqual(mockInteractor.sendCount, 1)

        // WHEN the person sends it all the same
        testee.sendAnywayButtonDidTap()
        // THEN
        XCTAssertEqual(mockInteractor.sendCount, 2)
    }

    func test_noAnswer_whenTheQuestionHasNoAnswerEither_shouldAskThePersonToWait() {
        for error in [URLError(.timedOut), URLError(.notConnectedToInternet)] {
            mockInteractor.outcomes = nil
            mockInteractor.errorOfLook = error

            sendWithoutAnswer()

            XCTAssertEqual(testee.isShowingNoAnswerAlert, true, "\(error)")
            XCTAssertEqual(testee.isShowingErrorDialog, false, "\(error)")
        }
    }

    func test_refusal_shouldNotAskThePersonToWait() {
        sendWithoutAnswer(error: NSError.instructureError("some error", code: HttpError.badRequest))

        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(testee.errorAlert.title, "The message was not sent")
        XCTAssertEqual(testee.errorAlert.message, "What you have written is still here.")
        XCTAssertEqual(testee.errorAlert.cancelButtonTitle, "Continue Writing")
        XCTAssertEqual(testee.errorAlert.confirmButtonTitle, "Retry")
        XCTAssertEqual(testee.bodyText, "some text")
        XCTAssertEqual(testee.isShowingNoAnswerAlert, false)
        XCTAssertEqual(mockInteractor.lookCount, 0)
    }

    func test_retry_whenTheMessageCanNotArriveAnyMore_shouldSendItWithoutAsking() {
        sendWithoutAnswer()
        mockInteractor.outcomes = [.notSent]
        letTheServerFinish()

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(mockInteractor.lookCount, 1)
        XCTAssertEqual(mockInteractor.sendCount, 2)
    }

    func test_retry_whenOnlySomeHaveIt_shouldSendItToTheOthers() {
        mockInteractor.outcomes = [.missing(recipientIDs: ["2"])]

        // WHEN the server can still be at work
        sendWithoutAnswer(toEach: ["1", "2"])
        // THEN
        XCTAssertEqual(testee.isShowingNoAnswerAlert, true)
        XCTAssertEqual(mockInteractor.sendCount, 1)

        // WHEN the person does not want to wait
        testee.sendAnywayButtonDidTap()
        // THEN
        XCTAssertEqual(mockInteractor.parameters?.recipientIDs, ["2"])
    }

    func test_retry_whenOnlySomeHaveItAndServerIsDone_shouldSendItToTheOthersWithoutAsking() {
        sendWithoutAnswer(toEach: ["1", "2"])
        mockInteractor.outcomes = [.missing(recipientIDs: ["2"])]
        testee.isShowingNoAnswerAlert = false
        letTheServerFinish()

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(mockInteractor.parameters?.recipientIDs, ["2"])
        XCTAssertEqual(testee.isShowingNoAnswerAlert, false)
    }

    func test_retry_whenCanvasLeavesOutAPerson_shouldSayWho() {
        sendWithoutAnswer(toEach: ["1", "2"])
        mockInteractor.outcomes = [.missing(recipientIDs: ["2"])]
        letTheServerFinish()
        mockInteractor.isSuccessfulMockFuture = false
        mockInteractor.error = NSError.instructureError("some error", code: HttpError.badRequest)

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(testee.isShowingNotReachedAlert, true)
        XCTAssertEqual(testee.notReachedAlert.message, "It was not possible to send it to name 2.")
        XCTAssertNil(router.dismissed)
        XCTAssertEqual(successCount, 0)

        // WHEN the person has read it
        testee.didReadNotReachedAlert()
        // THEN the page closes without the sign that the message was sent
        XCTAssertNotNil(router.dismissed)
        XCTAssertEqual(successCount, 0)
    }

    func test_retry_whenCanvasLeavesOutManyPeople_shouldSayThreeNamesAndTheNumberOfTheOthers() {
        let ids = ["1", "2", "3", "4", "5"]
        sendWithoutAnswer(toEach: ids)
        mockInteractor.outcomes = [.missing(recipientIDs: ids)]
        letTheServerFinish()
        mockInteractor.isSuccessfulMockFuture = false
        mockInteractor.error = NSError.instructureError("some error", code: HttpError.badRequest)

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(testee.notReachedAlert.message, "It was not possible to send it to name 1, name 2, name 3 and 2 more.")
    }

    func test_retry_whenItIsNotClear_shouldAskThePerson() {
        mockInteractor.outcomes = [.unclear]

        // WHEN something is there, but perhaps another message
        sendWithoutAnswer()
        // THEN
        XCTAssertEqual(testee.isShowingSendAgainDialog, true)
        XCTAssertEqual(testee.state, .data)
        XCTAssertEqual(mockInteractor.sendCount, 1)

        // WHEN the person wants it
        testee.sendAgainAlert.notifyCompletion(isConfirmed: true)
        // THEN
        XCTAssertEqual(mockInteractor.sendCount, 2)
    }

    func test_retry_whenAskedSeveralTimes_shouldSendOnceForOnePress() {
        mockInteractor.outcomes = [.unclear]
        sendWithoutAnswer()

        for _ in 1...3 {
            testee.didTapSend.accept(WeakViewController())
        }
        testee.sendAgainAlert.notifyCompletion(isConfirmed: true)

        XCTAssertEqual(mockInteractor.sendCount, 2)
    }

    func test_retry_whenThereIsNoNetwork_shouldShowTheNormalError() {
        sendWithoutAnswer()
        testee.isShowingNoAnswerAlert = false
        mockInteractor.outcomes = nil
        mockInteractor.errorOfLook = URLError(.notConnectedToInternet)

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(testee.isShowingNoAnswerAlert, false)
        XCTAssertEqual(mockInteractor.sendCount, 1)
    }

    func test_retry_whenTextIsChanged_shouldOnlyAskTheServerForTheOldOne() {
        // WHEN the old one has arrived
        sendWithoutAnswer()
        testee.isShowingNoAnswerAlert = false
        mockInteractor.outcomes = [.sent]
        testee.bodyText = "other text"
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(testee.isShowingSendAgainDialog, true)
        XCTAssertEqual(mockInteractor.sendCount, 1)

        // WHEN it has not: the new text cannot come two times
        sendWithoutAnswer()
        testee.isShowingNoAnswerAlert = false
        mockInteractor.sendCount = 1
        mockInteractor.outcomes = [.notSent]
        testee.bodyText = "other text"
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(mockInteractor.lookCount, 2)
        XCTAssertEqual(testee.isShowingNoAnswerAlert, false)
        XCTAssertEqual(mockInteractor.sendCount, 2)
    }

    func test_retry_whenMessageNeverLeftThePhone_shouldSendWithoutAsking() {
        sendWithoutAnswer(error: URLError(.notConnectedToInternet))
        XCTAssertEqual(testee.isShowingErrorDialog, true)

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(mockInteractor.lookCount, 0)
        XCTAssertEqual(mockInteractor.sendCount, 2)
    }

    func test_send_whenAnotherAccountIsTheCurrentOne_shouldNotSend() {
        testee = makeViewModel(options: .init(fromType: .new), scheduler: .immediate)
        environment.currentSession = .make(userID: "another user")

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(mockInteractor.sendCount, 0)
        XCTAssertEqual(testee.isShowingErrorDialog, true)
    }

    /// The first try fails, and from then on the server answers.
    private func sendWithoutAnswer(toEach recipientIDs: [String] = [], error: Error = URLError(.timedOut)) {
        testee = makeViewModel(options: .init(fromType: .new), scheduler: .immediate) { [weak self] in self?.successCount += 1 }
        testee.selectedRecipients.send(recipientIDs.map { Recipient(id: $0, name: "name \($0)", avatarURL: nil) })
        testee.sendIndividual = !recipientIDs.isEmpty
        testee.bodyText = "some text"
        mockInteractor.isSuccessfulMockFuture = false
        mockInteractor.error = error

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(testee.state, .data)
        mockInteractor.isSuccessfulMockFuture = true
        mockInteractor.lookCount = 0
    }

    private func letTheServerFinish() {
        Clock.mockNow(Date().addingTimeInterval(MessageDraft.waitingTime + 1))
        addTeardownBlock { Clock.reset() }
    }

    // MARK: - Swipe

    func test_canCloseAtOnce_whenOnlyTheAppHasWritten_shouldBeTrue() {
        testee = makeViewModel(options: .init(
            fieldsContents: .init(selectedContext: .init(course: .make()), subjectText: "some subject"),
            extras: .init(autoTeacherSelect: true)
        ))
        inboxSettingsInteractor.signature.send((true, "some signature"))
        waitUntil(5) { !testee.bodyText.isEmpty }
        XCTAssertEqual(testee.recipients.isEmpty, false)

        // WHEN the person has changed nothing
        // THEN
        XCTAssertEqual(testee.canCloseAtOnce, true)

        // WHEN the person has written something
        testee.bodyText = "some text" + testee.bodyText
        // THEN
        XCTAssertEqual(testee.canCloseAtOnce, false)
    }

    func test_swipe_whenSomethingIsWritten_shouldAskAsCancelDoes() throws {
        let page = PresentedPage(over: UIViewController())
        page.isModalInPresentation = true
        testee.pageDidAppear(WeakViewController(page))
        let presentation = try XCTUnwrap(page.presentationController)
        XCTAssertEqual(page.isModalInPresentation, false)

        // WHEN nothing is written
        // THEN
        XCTAssertEqual(presentation.delegate?.presentationControllerShouldDismiss?(presentation), true)

        // WHEN something is written
        testee.bodyText = "some text"
        // THEN
        XCTAssertEqual(presentation.delegate?.presentationControllerShouldDismiss?(presentation), false)
        presentation.delegate?.presentationControllerDidAttemptToDismiss?(presentation)
        XCTAssertEqual(testee.isShowingCancelDialog, true)
        XCTAssertNil(router.dismissed)
    }

    func test_swipe_whileMessageIsBeingSent_shouldDoNothing() throws {
        let page = PresentedPage(over: UIViewController())
        testee.pageDidAppear(WeakViewController(page))
        let presentation = try XCTUnwrap(page.presentationController)
        mockInteractor.isAnswerHeld = true
        testee.didTapSend.accept(WeakViewController(page))

        XCTAssertEqual(presentation.delegate?.presentationControllerShouldDismiss?(presentation), false)
        presentation.delegate?.presentationControllerDidAttemptToDismiss?(presentation)

        XCTAssertEqual(testee.isShowingCancelDialog, false)
    }

    func test_clearSearchedRecipients() {
        // Given
        let viewController = WeakViewController(UIViewController())
        let context = RecipientContext(course: Course.make())
        testee.textRecipientSearch = "ios"
        // When
        testee.courseDidSelect(selectedContext: context, viewController: viewController)
        testee.clearSearchedRecipients()
        // Then
        XCTAssertTrue(testee.searchedRecipients.isEmpty)
    }

    func test_selectedRecipients_disableToggle() {
        // Given
        let recipient = ReceiptStub.getRecipientExceedMaxLimit()
        // When
        testee.selectedRecipients.send(recipient)
        // Then
        XCTAssertTrue(testee.isSendIndividualToggleDisabled)
        XCTAssertTrue(testee.sendIndividual)
    }

    func test_selectedRecipients_setSendIndividualToPreviousState() {
        // Given
        testee.sendIndividual = false
        let recipientNotExceedMaxLimit = ReceiptStub.recipients
        let recipientExceedMaxLimit  = ReceiptStub.getRecipientExceedMaxLimit()

        testee.selectedRecipients.send(recipientExceedMaxLimit)
        XCTAssertTrue(testee.sendIndividual)

        // SendIndividual back to the pervious state
        testee.selectedRecipients.send(recipientNotExceedMaxLimit)
        XCTAssertFalse(testee.sendIndividual)
    }

    func testSignatureIsInsertedIfFlagIsTrue() {
        let signatureValue = "Test"
        let useSignatureValue = true
        inboxSettingsInteractor.reloadValues(secondsBeforeLoad: 0, signatureValue: signatureValue, useSignature: useSignatureValue)
        let exp = expectation(description: "signatureLoaded")
        testee.$bodyText
            .dropFirst()
            .sink { _ in
                exp.fulfill()
            }
            .store(in: &subscriptions)
        wait(for: [exp], timeout: 1)

        XCTAssertEqual(testee.bodyText, "\n\n---\n\(signatureValue)")
    }

    func testSignatureIsNotInsertedIfFlagIsFalse() {
        let signatureValue = "Test"
        let useSignatureValue = false
        inboxSettingsInteractor.reloadValues(secondsBeforeLoad: 0, signatureValue: signatureValue, useSignature: useSignatureValue)
        let pub = testee.$bodyText.dropFirst().eraseToAnyPublisher()

        XCTAssertNoOutput(pub)
    }

    func testSignatureIsNotInsertedIfDataIsLate() {
        let signatureValue = "Test"
        let useSignatureValue = true
        inboxSettingsInteractor.reloadValues(secondsBeforeLoad: 4, signatureValue: signatureValue, useSignature: useSignatureValue)
        let exp = expectation(description: "signatureLoaded")
        var initFlag = false
        inboxSettingsInteractor.signature
            .sink { _ in
                if initFlag { exp.fulfill() }
                initFlag = true
            }
            .store(in: &subscriptions)
        wait(for: [exp], timeout: 5)

        let pub = testee.$bodyText.dropFirst().eraseToAnyPublisher()

        XCTAssertNoOutput(pub)
    }

    func test_selectAllRecipientsInitially_true_allRecipientsAreAutoSelected() {
        // Given
        let context = RecipientContext(course: Course.make())
        let options = ComposeMessageOptions(
            fieldsContents: .init(selectedContext: context),
            extras: .init(selectAllRecipientsInitially: true)
        )

        // When
        testee = makeViewModel(options: options)

        // Then
        XCTAssertEqual(testee.selectedRecipients.value, ReceiptStub.recipients)
    }

    func test_selectAllRecipientsInitially_true_autoSelectOnlyHappensOnce() {
        // Given
        let context = RecipientContext(course: Course.make())
        let options = ComposeMessageOptions(
            fieldsContents: .init(selectedContext: context),
            extras: .init(selectAllRecipientsInitially: true)
        )
        testee = makeViewModel(options: options)
        XCTAssertEqual(testee.selectedRecipients.value.count, ReceiptStub.recipients.count)

        // When - switching to a new context should not auto-select recipients again
        let newContext = RecipientContext(course: Course.make())
        let viewController = WeakViewController(UIViewController())
        testee.courseDidSelect(selectedContext: newContext, viewController: viewController)

        // Then
        XCTAssertEqual(testee.selectedRecipients.value.count, 0)
    }

    func test_selectedRecipients_whenTeachersAreOfStudent_shouldNotTakeAllTeachersAfterFailure() {
        api.mock(
            GetSearchRecipientsRequest(context: .course("7"), qualifier: .teachers),
            error: NSError.instructureError("some error")
        )

        testee = makeViewModel(options: .init(
            fieldsContents: .init(selectedContext: .init(name: "some name", context: .course("7"))),
            extras: .init(autoTeacherSelect: true, teachersOfStudentID: "42")
        ))
        drainMainQueue()

        XCTAssertEqual(testee.selectedRecipients.value, [])
    }

    // MARK: - Anonymous task

    func test_anonymousTaskText_shouldGoWhenSomebodyIsChosen() {
        var testee = makeViewModel(options: .init(), scheduler: .immediate)
        XCTAssertEqual(testee.anonymousTaskText, nil)

        // WHEN the page comes from the list of an anonymous task
        let options = ComposeMessageOptions(extras: .init(isAnonymousTask: true))
        testee = makeViewModel(options: .init(queryItems: options.queryItems), scheduler: .immediate)
        // THEN
        XCTAssertEqual(testee.anonymousTaskText, "The assignment is anonymous. So no recipients are selected.")

        // WHEN
        testee.selectedRecipients.send([Recipient(id: "42", name: "name 42", avatarURL: nil)])
        // THEN
        XCTAssertEqual(testee.anonymousTaskText, nil)
    }

    private func makeFile(isUploaded: Bool) -> File {
        File.make(from: .make(id: "42"), removeID: !isUploaded, in: databaseClient)
    }

    private func makeViewModel(
        options: ComposeMessageOptions,
        interactor: ComposeMessageInteractor? = nil,
        scheduler: AnySchedulerOf<DispatchQueue> = .main,
        playSuccess: @escaping () -> Void = {}
    ) -> ComposeMessageViewModel {
        .init(
            options: options,
            interactor: interactor ?? mockInteractor,
            scheduler: scheduler,
            recipientInteractor: recipientInteractorMock,
            inboxSettingsInteractor: inboxSettingsInteractor,
            studentAccessInteractor: studentAccessInteractor,
            env: environment,
            playSuccess: playSuccess
        )
    }
}

private final class SnackBarPage: UIViewController, SnackBarProvider {
    let snackBarViewModel = SnackBarViewModel()
}

/// UIKit knows the page below only while both are in a window.
private final class PresentedPage: UIViewController {
    private let page: UIViewController
    override var presentingViewController: UIViewController? { page }

    init(over page: UIViewController) {
        self.page = page
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private class ComposeMessageInteractorMock: ComposeMessageInteractor {
    var didAnswer: ((APIConversation, MessageParameters) -> Void)?
    var didUploadFiles = PassthroughSubject<Result<Void, Error>, Never>()

    var attachments = CurrentValueSubject<[Core.File], Never>([])

    var isSuccessfulMockFuture = true
    var isCreateConversationCalled = false
    var isAddConversationMessageCalled = false
    var numberOfCallingAddFile: [URL] = []
    var isAddFileWithFileCalled = false
    var isRetryCalled = false
    var isCancelCalled = false
    var isRemoveFileCalled = false
    var parameters: MessageParameters?
    var sendCount = 0
    var error: Error = NSError.instructureError("some error", code: HttpError.badRequest)
    /// Nil if the server does not answer.
    var outcomes: [SendAttempt.Outcome]? = []
    var errorOfLook: Error = URLError(.timedOut)
    var lookCount = 0

    func outcomes(of attempts: [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error> {
        lookCount += 1
        return Result { [outcomes, errorOfLook] () throws -> [SendAttempt.Outcome] in
            guard let outcomes else { throw errorOfLook }
            return outcomes
        }.publisher.eraseToAnyPublisher()
    }

    func deletedFiles(among files: [File]) -> AnyPublisher<(files: [File], isComplete: Bool), Never> {
        Just((files: [], isComplete: true)).eraseToAnyPublisher()
    }

    func replaceDeleted(file: File, copy: URL?) -> File? { nil }

    func createConversation(parameters: Core.MessageParameters) -> Future<URLResponse?, any Error> {
        self.parameters = parameters
        sendCount += 1
        isCreateConversationCalled = true
        return mockFuture
    }

    func addConversationMessage(parameters: Core.MessageParameters) -> Future<URLResponse?, any Error> {
        self.parameters = parameters
        sendCount += 1
        isAddConversationMessageCalled = true
        return mockFuture
    }

    func addFile(url: URL) {
        numberOfCallingAddFile.append(url)
    }

    func addFile(url: URL) -> Core.File? {
        numberOfCallingAddFile.append(url)
        return nil
    }

    func addFile(file _: Core.File) {
        isAddFileWithFileCalled = true
    }

    func restore(_ attachment: MessageDraft.Attachment, copy: URL?) -> Core.File? { nil }

    func isFromCanvas(_ file: Core.File) -> Bool { false }

    func release() {}

    func retry(file: Core.File, copy: URL?) {
        isRetryCalled = true
    }

    func cancel() {
        isCancelCalled = true
    }

    func removeFile(file: Core.File) {
        isRemoveFileCalled = true
    }

    private var mockFuture: Future<URLResponse?, Error> {
        isSuccessfulMockFuture ? mockSuccessFuture : mockFailedFuture
    }

    private var mockFailedFuture: Future<URLResponse?, Error> {
        Future<URLResponse?, Error> { [error] promise in
            promise(.failure(error))
        }
    }

    /// The server has not answered before the test calls `answer`.
    var isAnswerHeld = false
    private(set) var answer: (() -> Void)?

    private var mockSuccessFuture: Future<URLResponse?, Error> {
        Future<URLResponse?, Error> { [self] promise in
            if isAnswerHeld {
                answer = { promise(.success(nil)) }
            } else {
                promise(.success(nil))
            }
        }
    }
}

private class InboxSettingsInteractorMock: InboxSettingsInteractor {
    private var subscriptions: [AnyCancellable] = []

    var state = CurrentValueSubject<StoreState, Never>(.data)
    var signature = CurrentValueSubject<(useSignature: Bool, String?), Never>((false, ""))
    var settings = CurrentValueSubject<Core.CDInboxSettings?, Never>(nil)
    var environmentSettings = CurrentValueSubject<Core.CDEnvironmentSettings?, Never>(nil)
    var isFeatureEnabled = CurrentValueSubject<Bool, Never>(false)

    var secondsBeforeLoad: Int = 0
    var signatureValue: String = ""
    var useSignature: Bool = false

    func reloadValues(secondsBeforeLoad: Int = 0, signatureValue: String = "", useSignature: Bool = false) {
        self.secondsBeforeLoad = secondsBeforeLoad
        self.signatureValue = signatureValue
        self.useSignature = useSignature
        Just(()).eraseToAnyPublisher()
            .delay(for: .seconds(secondsBeforeLoad), scheduler: DispatchQueue.main)
            .sink { [weak self] in
                self?.signature.send((useSignature, signatureValue))
            }
            .store(in: &subscriptions)
    }

    func refresh() { }

    func updateInboxSettings(inboxSettings: Core.CDInboxSettings) -> AnyPublisher<Void, any Error> {
        return Just(()).setFailureType(to: Error.self).eraseToAnyPublisher()
    }
}
