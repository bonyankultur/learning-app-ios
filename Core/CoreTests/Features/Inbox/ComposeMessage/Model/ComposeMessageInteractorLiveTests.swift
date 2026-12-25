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

        var answered: (conversation: APIConversation, parameters: MessageParameters)?
        testee.didAnswer = { answered = ($0, $1) }
        XCTAssertFinish(testee.createConversation(parameters: parameters))
        XCTAssertEqual(answered?.conversation.id, "1")
        XCTAssertEqual(answered?.parameters, parameters)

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
        XCTAssertFalse(uploadManager.uploadWasCalled)

        let url = URL.Directories.temporary.appendingPathComponent("upload-manager-add-test.txt")
        FileManager.default.createFile(atPath: url.path, contents: "hello".data(using: .utf8), attributes: nil)
        let file = testee.addFile(url: url)

        XCTAssertNotNil(file)
        XCTAssertTrue(uploadManager.uploadWasCalled)
    }

    func testFailedToAddFileWithURL() {
        XCTAssertFalse(uploadManager.uploadWasCalled)

        let url = URL(string: "https://instructure.com")!
        let file = testee.addFile(url: url)

        XCTAssertNil(file)
        XCTAssertFalse(uploadManager.uploadWasCalled)
    }

    func testAddFileFromUserFilesWithoutDuplicate() {
        var subscriptions: [AnyCancellable] = []
        let file = File.make(from: APIFile.make(folder_id: "1"))
        var attachments: [File] = []
        let exp = expectation(description: "fileAdded")
        // The file shows each step of its way.
        exp.assertForOverFulfill = false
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
        // The file shows each step of its way.
        exp.assertForOverFulfill = false
        testee.attachments.sink { files in
            attachments = files
            if !attachments.isEmpty { exp.fulfill() }
        }
        .store(in: &subscriptions)
        testee.addFile(file: file)
        wait(for: [exp], timeout: 5)

        XCTAssertTrue(attachments.contains(file))
    }

    // MARK: - Files from Canvas

    func test_addFile_whenTwoFilesHaveTheSameName_shouldSendEachWithItsOwnContent() {
        let download = makeTesteeWithDownload()
        download.contents = ["41": "content 41", "42": "content 42"]

        testee.addFile(file: makeFileInCanvas(id: "41"))
        testee.addFile(file: makeFileInCanvas(id: "42"))

        waitUntil(5) { testee.attachments.value.count == 2 && testee.attachments.value.allSatisfy { !$0.isUploaded } }
        let urls = testee.attachments.value.compactMap(\.localFileURL)
        XCTAssertEqual(urls.map(\.lastPathComponent), ["some name.txt", "some name.txt"])
        XCTAssertEqual(urls.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.sorted(), ["content 41", "content 42"])
        XCTAssertEqual(downloadFolders, [])
    }

    func test_addFile_whenServerHasNoSuchFile_shouldShowThatItFailedAndSendNothing() {
        let download = makeTesteeWithDownload()
        let file = makeFileInCanvas(id: "41")

        // WHEN the file is chosen
        testee.addFile(file: file)
        // THEN it is there at once, and the message waits for it
        XCTAssertEqual(testee.isFromCanvas(file), true)
        XCTAssertEqual(file.isReadyToSend, false)

        // WHEN the answer is 404
        waitUntil(5) { file.uploadError != nil }
        // THEN
        XCTAssertEqual(testee.isFromCanvas(file), true)
        XCTAssertEqual(file.isReadyToSend, false)
        XCTAssertEqual(uploadManager.uploadWasCalled, false)

        // WHEN the person tries again, and it is there now
        download.contents = ["41": "content 41"]
        testee.retry(file: file, copy: nil)
        // THEN
        waitUntil(5) { uploadManager.uploadWasCalled }
        XCTAssertEqual(testee.isFromCanvas(file), false)
    }

    func test_addFile_whenManyFilesAreChosen_shouldNotForgetOne() {
        makeTesteeWithDownload()
        let files = (100..<160).map { makeFileInCanvas(id: "\($0)") }

        files.forEach { testee.addFile(file: $0) }

        // The end of one step came before its file, and then the file was on its way for ever
        waitUntil(10) { files.allSatisfy { $0.uploadError != nil } }
        XCTAssertEqual(files.filter { $0.uploadError == nil }.count, 0)
    }

    func test_addFile_whenServerDoesNotNameTheFolder_shouldShowThatItFailed() {
        makeTesteeWithDownload().contents = ["41": "content 41"]
        api.mock(GetFolderByPath(context: .currentUser, path: "").request, error: URLError(.timedOut))
        let file = makeFileInCanvas(id: "41")

        testee.addFile(file: file)

        waitUntil(5) { file.uploadError != nil }
        XCTAssertEqual(file.isReadyToSend, false)
        XCTAssertEqual(uploadManager.uploadWasCalled, false)
    }

    func test_addFile_whenThePersonHasNeverHadAFileInAMessage_shouldMakeTheCopy() {
        makeTesteeWithDownload().contents = ["41": "content 41"]
        api.mock(
            GetFolderByPath(context: .currentUser, path: "").request,
            error: NSError.instructureError("some error", code: HttpError.notFound)
        )

        testee.addFile(file: makeFileInCanvas(id: "41"))

        waitUntil(5) { uploadManager.uploadWasCalled }
        XCTAssertEqual(testee.attachments.value.map(\.uploadError), [nil])
    }

    func test_addFile_whenTheAnswerIsAnotherPage_shouldShowThatItFailedAndSendNothing() {
        makeTesteeWithDownload().contents = ["41": "some login page"]
        let file = makeFileInCanvas(id: "41")

        testee.addFile(file: file)

        waitUntil(5) { file.uploadError != nil }
        XCTAssertEqual(uploadManager.uploadWasCalled, false)
        XCTAssertEqual(downloadFolders, [])
    }

    func test_addFile_whenTheNameHasAPointButNoEnding_shouldGiveItTheEnding() {
        makeTesteeWithDownload().contents = ["41": "content 41"]

        testee.addFile(file: makeFileInCanvas(id: "41", name: "some name 1.5"))

        waitUntil(5) { testee.attachments.value.first?.isUploaded == false }
        XCTAssertEqual(testee.attachments.value.first?.localFileURL?.lastPathComponent, "some name 1.5.txt")
    }

    func test_removeFile_whileItIsCopied_shouldNotBringItBack() {
        makeTesteeWithDownload().contents = ["41": "content 41"]
        let file = makeFileInCanvas(id: "41")

        testee.addFile(file: file)
        testee.removeFile(file: file)

        waitUntil(5) { downloadFolders.isEmpty }
        drainMainQueue()
        XCTAssertEqual(testee.attachments.value, [])
        XCTAssertEqual(uploadManager.uploadWasCalled, false)
        XCTAssertEqual(file.isUploading, false)
    }

    @discardableResult
    private func makeTesteeWithDownload() -> DownloadMock {
        let download = DownloadMock()
        testee = ComposeMessageInteractorLive(
            env: environment,
            batchId: "testId",
            uploadFolderPath: "",
            restrictForFolderPath: true,
            uploadManager: uploadManager,
            publisherProvider: download
        )
        return download
    }

    /// In another folder than the one for messages, and with the size of "content 41".
    private func makeFileInCanvas(id: String, name: String = "some name.txt") -> File {
        let url = URL(string: "https://canvas.instructure.com/files/" + id)
        let file = APIFile.make(id: ID(id), folder_id: "3", display_name: name, filename: "some_name.txt", url: url ?? .make(), size: 10)
        api.mock(GetFile(context: .currentUser, fileID: id).request, value: file)
        return File.make(from: file)
    }

    private var downloadFolders: [String] {
        let all = try? FileManager.default.contentsOfDirectory(atPath: URL.Directories.temporary.path)
        return (all ?? []).filter { $0.hasPrefix("message-file-") }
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
            value: makeSentConversation(id: "43", receiver: "2", messages: [makeSentMessage(fileIDs: ["41"])])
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

    private func makeSentMessage(fileIDs: [String] = []) -> APIConversationMessage {
        let userID = environment.currentSession?.userID ?? ""
        return .make(
            created_at: sentAt ?? .distantPast,
            body: "some text",
            author_id: userID,
            attachments: fileIDs.map { .make(id: ID($0)) },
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
            isAnswer: isAnswer,
            startedAt: Date()
        )
    }

    func test_retry_shouldUploadOnlyAFileThatFailed() {
        let file = File.make(from: .make(id: "1"), removeID: true, in: uploadManager.viewContext)
        file.localFileURL = workingDirectory.appendingPathComponent("some name.txt")

        // WHEN the file is on its way
        testee.retry(file: file, copy: nil)
        // THEN
        XCTAssertEqual(uploadManager.uploadWasCalled, false)

        // WHEN the upload failed
        file.uploadError = "some error"
        testee.retry(file: file, copy: nil)
        // THEN
        XCTAssertEqual(uploadManager.uploadWasCalled, true)
    }

    // MARK: - Nightly download

    func test_nightlyDownload_shouldShowTheFileAndUploadNothing() throws {
        environment.userDidLogin(session: currentSession)
        makeTesteeWithDownload().contents = ["41": "content 41"]
        let fileInCanvas = makeFileInCanvas(id: "41")

        // WHEN the download has another account open
        environment.userDidLogin(session: .make(userID: "some other id"), isSilent: true)
        let file = try XCTUnwrap(testee.addFile(url: makeCopy()))
        testee.addFile(file: fileInCanvas)
        // THEN
        let text = "This is not possible right now. Try again in a while."
        waitUntil(5) { testee.attachments.value.count == 2 }
        XCTAssertEqual([file, fileInCanvas].map(\.uploadError), [text, text])
        XCTAssertEqual(uploadManager.uploadWasCalled, false)

        // WHEN it has come to its end, and the person tries again
        environment.userDidLogin(session: currentSession)
        testee.retry(file: file, copy: nil)
        // THEN
        XCTAssertEqual(uploadManager.uploadWasCalled, true)
    }

    func test_addFile_whenAnotherPersonIsOnTheScreen_shouldBelongToThePersonOfThePage() throws {
        let owner = LoginSession.make(userID: "some id")
        environment.userDidLogin(session: owner)
        makeTesteeWithDownload()
        environment.userDidLogin(session: .make(userID: "some other id"))

        let file = try XCTUnwrap(testee.addFile(url: makeCopy()))

        XCTAssertEqual(file.user?.id, owner.userID)
    }

    // MARK: - Drafts

    func test_restore_whenServerHasTheFile_shouldShowItAndNotUploadIt() {
        let file = testee.restore(makeAttachment(id: "42"), copy: nil)

        XCTAssertEqual(file?.id, "42")
        XCTAssertEqual(file?.shownName, "some name")
        XCTAssertEqual(uploadManager.uploadWasCalled, false)
        waitUntil(5) { testee.attachments.value.count == 1 }
        XCTAssertEqual(testee.attachments.value.first, file)
        XCTAssertEqual(file.map(testee.isFromCanvas), false)
    }

    func test_restore_whenThePersonHadTheFileInCanvas_shouldKnowIt() {
        let file = testee.restore(makeAttachment(id: "42", isFromCanvas: true), copy: nil)

        waitUntil(5) { testee.attachments.value.count == 1 }
        XCTAssertEqual(file.map(testee.isFromCanvas), true)
    }

    func test_restore_whenFileIsNotUploaded_shouldUploadItAndLeaveTheCopyOfTheDraft() throws {
        let copy = try makeCopy()

        let file = testee.restore(makeAttachment(id: nil), copy: copy)

        XCTAssertEqual(uploadManager.uploadWasCalled, true)
        XCTAssertNotNil(file?.localFileURL)
        XCTAssertNotEqual(file?.localFileURL, copy)
        XCTAssertEqual(FileManager.default.fileExists(atPath: copy.path), true)
    }

    func test_restore_whenTheUploadCannotHaveACopy_shouldShowTheFileAsFailed() throws {
        let file = try XCTUnwrap(testee.restore(
            makeAttachment(id: nil),
            copy: workingDirectory.appendingPathComponent("not there.txt")
        ))

        XCTAssertNotNil(file.uploadError)
        XCTAssertEqual(file.isUploaded, false)
        XCTAssertEqual(uploadManager.uploadWasCalled, false)
        waitUntil(5) { testee.attachments.value.count == 1 }

        // WHEN there is room now
        testee.retry(file: file, copy: try makeCopy())
        // THEN
        XCTAssertNotNil(file.localFileURL)
        XCTAssertEqual(uploadManager.uploadWasCalled, true)
    }

    func test_restore_whenTheCopyOfAFileFromCanvasWasNotReady_shouldMakeIt() throws {
        makeTesteeWithDownload().contents = ["42": "content 42"]
        _ = makeFileInCanvas(id: "42")

        let file = try XCTUnwrap(testee.restore(makeAttachment(id: "42", isFromCanvas: true, needsCopy: true), copy: nil))

        XCTAssertEqual(file.isReadyToSend, false)
        waitUntil(5) { uploadManager.uploadWasCalled }
        XCTAssertEqual(testee.isFromCanvas(file), false)
    }

    // MARK: - Files that are deleted in Canvas

    func test_deletedFiles_shouldBeOnlyThoseThatTheServerDoesNotFind() throws {
        let files = try ["41", "42"].map { try XCTUnwrap(testee.restore(makeAttachment(id: $0), copy: nil)) }
        api.mock(GetFileRequest(context: nil, fileID: "41", include: []), value: .make(id: "41"))

        // WHEN
        api.mock(GetFileRequest(context: nil, fileID: "42", include: []), error: NSError.instructureError("some error", code: HttpError.notFound))
        // THEN
        XCTAssertFirstValue(testee.deletedFiles(among: files)) { deleted in
            XCTAssertEqual(deleted.files, [files[1]])
            XCTAssertEqual(deleted.isComplete, true)
        }

        // WHEN there is no clear answer
        api.mock(GetFileRequest(context: nil, fileID: "42", include: []), error: URLError(.timedOut))
        // THEN
        XCTAssertFirstValue(testee.deletedFiles(among: files)) { deleted in
            XCTAssertEqual(deleted.files, [])
            XCTAssertEqual(deleted.isComplete, false)
        }
    }

    func test_replaceDeleted_whenThereIsACopy_shouldUploadIt() throws {
        let file = try XCTUnwrap(testee.restore(makeAttachment(id: "42"), copy: nil))

        let newFile = try XCTUnwrap(testee.replaceDeleted(file: file, copy: try makeCopy()))

        XCTAssertEqual(uploadManager.uploadWasCalled, true)
        XCTAssertNotNil(newFile.localFileURL)
        waitUntil(5) { testee.attachments.value == [newFile] }
    }

    func test_replaceDeleted_whenThereIsNoCopy_shouldKeepARowForIt() throws {
        for isFromCanvas in [false, true] {
            let file = try XCTUnwrap(testee.restore(makeAttachment(id: "42", isFromCanvas: isFromCanvas), copy: nil))

            let newFile = try XCTUnwrap(testee.replaceDeleted(file: file, copy: nil))

            XCTAssertEqual(newFile.shownName, "some name")
            XCTAssertEqual(newFile.isUploaded, false)
            XCTAssertNotNil(newFile.uploadError)
            waitUntil(5) { testee.attachments.value == [newFile] }
            testee.removeFile(file: newFile)
        }
        XCTAssertEqual(uploadManager.uploadWasCalled, false)
    }

    private func makeCopy() throws -> URL {
        let copy = workingDirectory.appendingPathComponent("some name.txt")
        try Data("some data".utf8).write(to: copy)
        return copy
    }

    private func makeAttachment(id: String?, isFromCanvas: Bool = false, needsCopy: Bool = false) -> MessageDraft.Attachment {
        .init(
            name: "some name",
            size: 42,
            mimeClass: nil,
            contentType: nil,
            id: id,
            isFromCanvas: isFromCanvas,
            needsCopy: needsCopy
        )
    }

    func testCancel() {
        var subscriptions: [AnyCancellable] = []
        var attachments: [File] = []
        let fileAddedExp = expectation(description: "fileAdded")
        // The file shows each step of its way.
        fileAddedExp.assertForOverFulfill = false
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
        // The file shows each step of its way.
        fileAddedExp.assertForOverFulfill = false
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
        // The file shows each step of its way.
        fileAddedExp.assertForOverFulfill = false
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

    /// Gives each address its own content, and all under the same name, as the server can do.
    private final class DownloadMock: URLSessionDataTaskPublisherProvider {
        /// By the last part of the address. Without a content, the server has no file there.
        var contents: [String: String] = [:]

        func getPublisher(for request: URLRequest) -> AnyPublisher<(tempURL: URL, fileName: String), Error> {
            guard let content = request.url.flatMap({ contents[$0.lastPathComponent] }) else {
                return Fail(error: NSError.instructureError("some error", code: HttpError.notFound)).eraseToAnyPublisher()
            }
            let url = URL.Directories.temporary.appendingPathComponent(UUID.string)
            return Result { try Data(content.utf8).write(to: url) }
                .publisher
                .map { (tempURL: url, fileName: "download") }
                .eraseToAnyPublisher()
        }
    }
}
