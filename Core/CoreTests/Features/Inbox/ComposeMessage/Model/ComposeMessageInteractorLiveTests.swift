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
import XCTest

class ComposeMessageInteractorLiveTests: CoreTestCase {
    private var testee: ComposeMessageInteractorLive!

    override func setUp() {
        super.setUp()
        mockData()

        testee = ComposeMessageInteractorLive(env: environment, batchId: "testId", uploadFolderPath: "", uploadManager: uploadManager)
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    func testFailedCreate() {
        let subject = "Test subject"
        let body = "Test body"
        let recipients = ["1", "2"]
        let canvasContext = "1"
        let attachments: [String]? = nil
        let createConversationRequest = CreateConversation(
            subject: subject,
            body: body,
            recipientIDs: recipients,
            canvasContextID: canvasContext,
            attachmentIDs: attachments
        ).request

        let parameters = MessageParameters(subject: subject, body: body, recipientIDs: recipients, context: Context.course(canvasContext), bulkMessage: false)
        api.mock(createConversationRequest, value: nil, response: nil, error: NSError.instructureError("Failure"))

        XCTAssertFailure(testee.createConversation(parameters: parameters))
    }

    func testSuccessfulCreate() {
        let subject = "Test subject"
        let body = "Test body"
        let recipients = ["1", "2"]
        let canvasContext = "1"
        let attachments: [String]? = nil
        let createConversationRequest = CreateConversation(
            subject: subject,
            body: body,
            recipientIDs: recipients,
            canvasContextID: canvasContext,
            attachmentIDs: attachments
        ).request
        let value = [APIConversation.make(id: "1")]
        let parameters = MessageParameters(subject: subject, body: body, recipientIDs: recipients, context: Context.course(canvasContext), bulkMessage: false)
        api.mock(createConversationRequest, value: value)

        XCTAssertFinish(testee.createConversation(parameters: parameters))

        waitForState(.data)
    }

    func testFailedMessageAdd() {
        let subject = "Test subject"
        let body = "Test body"
        let recipients = ["1", "2"]
        let canvasContext = "1"
        let conversation = "1"
        let attachments: [String]? = nil
        let includedMessages = ["1"]
        let addConversationMessageRequest = AddMessage(
            conversationID: canvasContext,
            attachmentIDs: attachments,
            body: body,
            recipientIDs: recipients,
            includedMessages: includedMessages
        ).request
        let parameters = MessageParameters(
            subject: subject,
            body: body,
            recipientIDs: recipients,
            context: Context.course(canvasContext),
            conversationID: conversation,
            bulkMessage: false,
            includedMessages: includedMessages
        )
        api.mock(addConversationMessageRequest, value: nil, response: nil, error: NSError.instructureError("Failure"))

        XCTAssertFailure(testee.addConversationMessage(parameters: parameters))
    }

    func testSuccessfulMessageAdd() {
        let subject = "Test subject"
        let body = "Test body"
        let recipients = ["1", "2"]
        let canvasContext = "1"
        let conversation = "1"
        let attachments: [String]? = nil
        let includedMessages = ["1"]
        let addConversationMessageRequest = AddMessage(
            conversationID: canvasContext,
            attachmentIDs: attachments,
            body: body,
            recipientIDs: recipients,
            includedMessages: includedMessages
        ).request
        let value = APIConversation.make(id: "1")
        let parameters = MessageParameters(
            subject: subject,
            body: body,
            recipientIDs: recipients,
            context: Context.course(canvasContext),
            conversationID: conversation,
            bulkMessage: false,
            includedMessages: includedMessages
        )
        api.mock(addConversationMessageRequest, value: value)

        XCTAssertFinish(testee.addConversationMessage(parameters: parameters))

        waitForState(.data)
    }

    func testAddFileWithURL() {
        XCTAssertFalse(uploadManager.addWasCalled)
        XCTAssertFalse(uploadManager.uploadWasCalled)

        let url = URL.Directories.temporary.appendingPathComponent("upload-manager-add-test.txt")
        FileManager.default.createFile(atPath: url.path, contents: "hello".data(using: .utf8), attributes: nil)
        testee.addFile(url: url)

        XCTAssertTrue(uploadManager.addWasCalled)
        XCTAssertTrue(uploadManager.uploadWasCalled)
    }

    func testFailedToAddFileWithURL() {
        XCTAssertFalse(uploadManager.addWasCalled)
        XCTAssertFalse(uploadManager.uploadWasCalled)

        let url = URL(string: "https://instructure.com")!
        testee.addFile(url: url)

        XCTAssertTrue(uploadManager.addWasCalled)
        XCTAssertFalse(uploadManager.uploadWasCalled)
    }

    func testAddFileFromUserFilesWithoutDuplicate() {
        var subscriptions: [AnyCancellable] = []
        let file = File.make(from: APIFile.make(folder_id: "1"))
        var attachments: [File] = []
        let exp = expectation(description: "fileAdded")
        testee.attachments.sink { files in
            attachments = files
            if !attachments.isEmpty { exp.fulfill() }
        }
        .store(in: &subscriptions)

        testee.addFile(file: file)
        wait(for: [exp], timeout: 5)

        XCTAssertTrue(attachments.contains(file))
    }

    func testAddFileFromUserFilesWithDuplicate() {
        var subscriptions: [AnyCancellable] = []
        let path = ""
        testee = ComposeMessageInteractorLive(env: environment, batchId: "testId", uploadFolderPath: path, restrictForFolderPath: true, uploadManager: uploadManager)
        let rootFolderRequest = GetContextFolderHierarchyRequest(context: .currentUser, fullPath: path)
        let rootFolderResponse = [APIFolder.make(id: "1")]
        api.mock(rootFolderRequest, value: rootFolderResponse)
        let uploadFolderRequest = GetFolderByPath(context: .currentUser, path: path)
        let uploadFolderResponse = [APIFolder.make(id: "1")]
        api.mock(uploadFolderRequest, value: uploadFolderResponse)

        let file = File.make(from: APIFile.make(id: "1", folder_id: "3"))
        var attachments: [File] = []
        let exp = expectation(description: "fileAdded")
        testee.attachments.sink { files in
            attachments = files
            if !attachments.isEmpty { exp.fulfill() }
        }
        .store(in: &subscriptions)
        testee.addFile(file: file)
        wait(for: [exp], timeout: 5)

        XCTAssertTrue(attachments.contains(file))
    }

    // MARK: - Outcomes

    func test_outcomes_ofAnswer_shouldReadItsConversation() {
        mockServer(GetConversationRequest(id: "7", include: []), value: .make(messages: [makeSentMessage()]))

        XCTAssertSingleOutputEquals(testee.outcomes(of: [makeAttempt(isAnswer: true)]), [.sent])
    }

    func test_outcomes_ofNewMessages_shouldReadInFullWhatTheListFinds() {
        // Two people have got the same text within a minute
        mockServer(GetConversationsRequest(include: [], perPage: 100, scope: .sent, filter: nil), value: [
            makeSentConversation(id: "42", receiver: "1"),
            makeSentConversation(id: "43", receiver: "2")
        ])
        mockServer(
            GetConversationRequest(id: "42", include: []),
            value: makeSentConversation(id: "42", receiver: "1", messages: [makeSentMessage()])
        )
        mockServer(
            GetConversationRequest(id: "43", include: []),
            value: makeSentConversation(id: "43", receiver: "2", messages: [makeSentMessage(fileNames: ["file 1"])])
        )

        XCTAssertSingleOutputEquals(
            testee.outcomes(of: ["1", "2", "3"].map { makeAttempt(receiver: $0) }),
            // The second one has another file, and the third person has got nothing
            [.sent, .notSent, .notSent]
        )
    }

    func test_outcomes_whenOneCannotBeReadInFull_shouldFail() {
        mockServer(
            GetConversationsRequest(include: [], perPage: 100, scope: .sent, filter: nil),
            value: [makeSentConversation(id: "42", receiver: "1")]
        )
        api.mock(GetConversationRequest(id: "42", include: []), error: URLError(.timedOut))

        XCTAssertFailure(testee.outcomes(of: [makeAttempt()]))
    }

    func test_outcomes_whenServerDoesNotAnswer_shouldFail() {
        api.mock(GetConversationRequest(id: "7", include: []), error: URLError(.timedOut))

        XCTAssertFailure(testee.outcomes(of: [makeAttempt(isAnswer: true)]))
    }

    private func mockServer<Request: APIRequestable>(_ request: Request, value: Request.Response) {
        api.mock(request, value: value, response: HTTPURLResponse(
            url: .make(), statusCode: 200, httpVersion: nil, headerFields: ["Date": "Mon, 15 Sep 2025 10:00:02 GMT"]
        ))
    }

    private var sentAt: Date? { ISO8601DateFormatter().date(from: "2025-09-15T10:00:01Z") }

    private func makeSentMessage(fileNames: [String] = []) -> APIConversationMessage {
        let userID = environment.currentSession?.userID ?? ""
        return .make(
            created_at: sentAt ?? .distantPast,
            body: "some text",
            author_id: userID,
            attachments: fileNames.map { .make(display_name: $0) },
            participating_user_ids: [ID(userID), "11"]
        )
    }

    private func makeSentConversation(id: String, receiver: String, messages: [APIConversationMessage]? = nil) -> APIConversation {
        .make(
            id: id,
            subject: "some subject",
            last_authored_message: "some text",
            last_authored_message_at: sentAt,
            audience: ["1" + receiver],
            messages: messages
        )
    }

    private func makeAttempt(receiver: String = "1", isAnswer: Bool = false) -> SendAttempt {
        .init(
            parameters: .init(
                subject: "some subject",
                body: "some text",
                recipientIDs: ["1" + receiver],
                conversationID: "7",
                bulkMessage: false
            ),
            fileNames: [],
            isAnswer: isAnswer,
            startedAt: Date()
        )
    }

    func test_retry_shouldUploadOnlyAFileThatFailed() {
        let file = File.make(from: .make(id: "1"), removeID: true, in: uploadManager.viewContext)

        // WHEN the file is on its way
        testee.retry(file: file)
        // THEN
        XCTAssertEqual(uploadManager.uploadWasCalled, false)

        // WHEN the upload failed
        file.uploadError = "some error"
        testee.retry(file: file)
        // THEN
        XCTAssertEqual(uploadManager.uploadWasCalled, true)
    }

    func testCancel() {
        var subscriptions: [AnyCancellable] = []
        var attachments: [File] = []
        let fileAddedExp = expectation(description: "fileAdded")
        let fileRemovedExp = expectation(description: "fileRemoved")
        var fileAddedFlag = false
        var fileRemovedFlag = false

        let file = File.make(from: APIFile.make(folder_id: "1"))
        testee.attachments.sink { files in
            attachments = files
            if !attachments.isEmpty { fileAddedFlag = true; fileAddedExp.fulfill() }
            if attachments.isEmpty && fileAddedFlag && !fileRemovedFlag { fileRemovedFlag = true; fileRemovedExp.fulfill() }
        }
        .store(in: &subscriptions)
        testee.addFile(file: file)

        wait(for: [fileAddedExp], timeout: 5)
        XCTAssertTrue(attachments.contains(file))

        testee.cancel()

        wait(for: [fileRemovedExp], timeout: 5)
        XCTAssertFalse(attachments.contains(file))
    }

    func testRemoveAlreadyUploadedFile() {
        testee = ComposeMessageInteractorLive(env: environment, batchId: "testRemoveAlreadyUploadedFile", uploadFolderPath: "", uploadManager: uploadManager)
        var subscriptions: [AnyCancellable] = []
        var attachments: [File] = []
        let fileAddedExp = expectation(description: "fileAdded")
        let fileRemovedExp = expectation(description: "fileRemoved")
        var fileAddedFlag = false
        var fileRemovedFlag = false

        let file = File.make(from: APIFile.make(folder_id: "1"))
        testee.attachments.sink { files in
            attachments = files
            if !attachments.isEmpty && !fileAddedFlag { fileAddedFlag = true; fileAddedExp.fulfill() }
            if attachments.isEmpty && fileAddedFlag && !fileRemovedFlag {  fileRemovedFlag = true; fileRemovedExp.fulfill() }
        }
        .store(in: &subscriptions)

        testee.addFile(file: file)
        wait(for: [fileAddedExp], timeout: 5)
        XCTAssertTrue(attachments.contains(file))

        testee.removeFile(file: file)
        wait(for: [fileRemovedExp], timeout: 5)
        XCTAssertFalse(attachments.contains(file))
    }

    func testRemoveAndDeleteUploadedFile() {
        testee = ComposeMessageInteractorLive(env: environment, batchId: "testRemoveAndDeleteUploadedFile", uploadFolderPath: "", uploadManager: uploadManager)
        var subscriptions: [AnyCancellable] = []
        var attachments: [File] = []
        let fileAddedExp = expectation(description: "fileAdded")
        let fileRemovedExp = expectation(description: "fileRemoved")
        var fileAddedFlag = false
        var fileRemovedFlag = false
        var file: File?
        let deleteRequest = DeleteFileRequest(fileID: "1")
        let deleteResponse = APIFile.make()
        api.mock(deleteRequest, value: deleteResponse)

        let url = URL.Directories.temporary.appendingPathComponent("upload-manager-add-test.txt")
        FileManager.default.createFile(atPath: url.path, contents: "hello".data(using: .utf8), attributes: nil)
        testee.attachments.sink { files in
            attachments = files
            if !attachments.isEmpty && !fileAddedFlag {
                fileAddedFlag = true
                fileAddedExp.fulfill()
                file = files.first
            }
            if attachments.isEmpty && fileAddedFlag && !fileRemovedFlag {
                fileRemovedFlag = true
                fileRemovedExp.fulfill()
            }
        }
        .store(in: &subscriptions)

        testee.addFile(url: url)
        wait(for: [fileAddedExp], timeout: 5)
        XCTAssertTrue(attachments.contains(file!))
        file?.id = "1"

        testee.removeFile(file: file!)
        wait(for: [fileRemovedExp], timeout: 5)
        XCTAssertFalse(attachments.contains(file!))
    }

    private func mockData() {
        let course1 = APICourse.make(
            id: "1",
            name: "Course 1"
        )
        let course2 = APICourse.make(
            id: "2",
            name: "Course 2"
        )
        let courses = [course1, course2]

        api.mock(GetInboxCourseList(), value: courses)

        let uploadFolderRequest = GetFolderByPath(context: .currentUser, path: "")
        let uploadFolderResponse = [APIFolder.make(id: "1")]
        api.mock(uploadFolderRequest, value: uploadFolderResponse)
    }

    private func waitForState(_ state: StoreState) {
        let stateUpdate = expectation(description: "Expected state reached")
        stateUpdate.assertForOverFulfill = false
        stateUpdate.fulfill()
        wait(for: [stateUpdate], timeout: 1)
    }

    private class URLSessionDataTaskPublisherProviderMock: URLSessionDataTaskPublisherProvider {
        let savedURL = URL.Directories.documents.appendingPathComponent("test.txt")

        func getPublisher(for request: URLRequest) -> AnyPublisher<(tempURL: URL, fileName: String), Error> {
            return Just((tempURL: savedURL, fileName: "testOverwritten.txt"))
                .setFailureType(to: Error.self)
                .eraseToAnyPublisher()
        }
    }
}
