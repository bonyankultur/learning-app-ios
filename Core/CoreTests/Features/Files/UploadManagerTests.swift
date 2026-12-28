//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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
@testable import Core
import XCTest
import CoreData

class UploadManagerTests: CoreTestCase {
    struct TestProcess: ProcessManager {
        func performExpiringActivity(reason: String, completion: @escaping (Bool) -> Void) {
            completion(false)
        }
    }

    let uploadContext: FileUploadContext = .context(Context(.course, id: "1"))
    lazy var  manager = UploadManager(env: environment, identifier: "upload-manager-tests")
    var context: NSManagedObjectContext {
        return UploadManager.shared.viewContext
    }
    lazy var url: URL = {
        let url = URL.Directories.temporary.appendingPathComponent("upload-manager.txt")
        FileManager.default.createFile(atPath: url.path, contents: "hey".data(using: .utf8), attributes: nil)
        return url
    }()
    lazy var encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    override func setUp() {
        super.setUp()
        manager.localNotifications = LocalNotificationsInteractor(notificationCenter: notificationCenter)
        LoginSession.clearAll()
        manager.process = TestProcess()
        UUID.mock("abcdefg")
    }

    func testUploadURLDefault() throws {
        UUID.mock("default")
        let expected = UnsentWorkFolder.shared.uploads
            .appendingPathComponent("default/")
            .appendingPathComponent(url.lastPathComponent)
        XCTAssertEqual(try manager.copyFileToSharedContainer(url), expected)
    }

    func testUploadURLSharedContainer() throws {
        UUID.mock("shared")
        let expected = URL
            .Directories
            .sharedContainer(appGroup: "group.com.instructure.icanvas")?
            .appendingPathComponent("uploads/shared/")
            .appendingPathComponent(url.lastPathComponent)
        let manager = UploadManager(env: environment, identifier: "test", sharedContainerIdentifier: "group.com.instructure.icanvas")
        XCTAssertEqual(try manager.copyFileToSharedContainer(url), expected)
    }

    func testAddAndSubscribe() throws {
        let expectation = XCTestExpectation(description: "subscribe event")
        let store = manager.subscribe(batchID: "1") {
            expectation.fulfill()
        }
        let url = URL.Directories.temporary.appendingPathComponent("upload-manager-add-test.txt")
        FileManager.default.createFile(atPath: url.path, contents: "hello".data(using: .utf8), attributes: nil)
        try manager.add(url: url, batchID: "1")
        wait(for: [expectation], timeout: 1)
        XCTAssertEqual(store.count, 1)
        let file = try XCTUnwrap(store.first)
        XCTAssertGreaterThan(file.size, 0)
    }

    func testSubscribeScopedToBatchAndUser() {
        let good = context.insert() as File
        good.filename = "good.file"
        good.displayName = "Good subscribe file"
        good.batchID = "1"
        good.setUser(session: currentSession)
        let badBatch = context.insert() as File
        badBatch.filename = "badBatch.file"
        badBatch.batchID = "2"
        badBatch.user = good.user
        let badUser = context.insert() as File
        badUser.filename = "badUser.file"
        badUser.batchID = good.batchID
        badUser.user = File.User(id: "bad", baseURL: currentSession.baseURL, masquerader: nil)
        try! context.save()
        // The parent's view of the same person, and another person with the same number on another server
        let childView = context.insert() as File
        childView.filename = "childView.file"
        childView.batchID = good.batchID
        childView.setUser(session: LoginSession.make(
            baseURL: currentSession.baseURL,
            masquerader: currentSession.baseURL.appendingPathComponent("users/7"),
            userID: currentSession.userID
        ))
        let otherServer = context.insert() as File
        otherServer.filename = "otherServer.file"
        otherServer.batchID = good.batchID
        otherServer.setUser(session: LoginSession.make(baseURL: URL(string: "https://other.instructure.com")!, userID: currentSession.userID))
        try! context.save()
        let store = manager.subscribe(batchID: good.batchID!) {}
        XCTAssertEqual(store.count, 1)
        XCTAssertEqual(store.first, good)
    }

    func testUploadBatch() throws {
        let file = try manager.add(url: url, batchID: "1")
        let mock = mockUpload(fileURL: file.localFileURL!, target: mockTarget(name: url.lastPathComponent, size: 0, context: uploadContext))
        mock.suspend()
        manager.upload(batch: "1", to: uploadContext)
        XCTAssertEqual(mock.queue.first?.state, .running)
    }

    func testUploadURL() throws {
        let mock = mockUpload(fileURL: url, target: mockTarget(name: url.lastPathComponent, size: 0, context: uploadContext))
        mock.suspend()
        manager.upload(url: url, batchID: "testBatchID", to: uploadContext)
        XCTAssertEqual(mock.queue.first?.state, .running)
    }

    func testUploadFile() throws {
        let file = try manager.add(url: url, batchID: "1")
        let mock = mockUpload(fileURL: file.localFileURL!, target: mockTarget(name: url.lastPathComponent, size: 0, context: uploadContext), taskID: "1")
        mock.suspend()
        UUID.mock("1")
        manager.upload(file: file, to: .context(Context(.course, id: "1")))
        XCTAssertEqual(mock.queue.first?.state, .running)
        context.refresh(file, mergeChanges: true)
        XCTAssertEqual(file.taskID, "1")
    }

    func testSessionTaskDidCompleteWithUpload() throws {
        LoginSession.add(currentSession)
        let file = try manager.add(url: url, batchID: "testBatchID")
        file.taskID = "1"
        try context.save()
        XCTAssertTrue(file.isUploading)
        let data = try encoder.encode(APIFile.make(id: "1"))
        let task = manager.backgroundSession.dataTask(with: URLRequest(url: .make()))
        task.taskID = "1"
        manager.urlSession(manager.backgroundSession, dataTask: task, didReceive: data)
        manager.urlSession(manager.backgroundSession, task: task, didCompleteWithError: nil)
        context.refresh(file, mergeChanges: true)
        XCTAssertNil(file.taskID)
        XCTAssertNil(file.uploadError)
        XCTAssertFalse(file.isUploading)
        XCTAssertEqual(file.id, "1")
    }

    func testSessionTaskDidCompleteSubmissionUpload() throws {
        let page = UIViewController()
        window.rootViewController = page
        let fileManager = FileManager.default
        let oneURL = URL.Directories.temporary.appendingPathComponent("oneURL.txt")
        try "one".write(to: oneURL, atomically: false, encoding: .utf8)
        let twoURL = URL.Directories.temporary.appendingPathComponent("twoURL.txt")
        try "two".write(to: twoURL, atomically: false, encoding: .utf8)
        XCTAssertTrue(fileManager.fileExists(atPath: oneURL.path))
        XCTAssertTrue(fileManager.fileExists(atPath: twoURL.path))
        LoginSession.add(currentSession)
        let task1 = manager.backgroundSession.dataTask(with: URLRequest(url: .make()))
        task1.taskID = "1"
        let task2 = manager.backgroundSession.dataTask(with: URLRequest(url: .make()))
        task2.taskID = "2"
        mockSubmission(courseID: "1", assignmentID: "2", fileIDs: ["1", "2"], taskID: "3")
        Assignment.make(from: .make(id: "2", name: "some assignmentName"))
        try databaseClient.save()

        let one = try manager.add(url: oneURL, batchID: "assignment-2")
        one.taskID = "1"
        one.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
        let two = try manager.add(url: twoURL, batchID: "assignment-2")
        two.taskID = "2"
        two.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
        try context.save()

        let data1 = try encoder.encode(APIFile.make(id: "1"))
        let data2 = try encoder.encode(APIFile.make(id: "1"))

        manager.urlSession(manager.backgroundSession, dataTask: task1, didReceive: data1)
        manager.urlSession(manager.backgroundSession, dataTask: task2, didReceive: data2)
        manager.urlSession(manager.backgroundSession, task: task1, didCompleteWithError: nil)
        manager.urlSession(manager.backgroundSession, task: task2, didCompleteWithError: nil)

        let store = manager.subscribe(batchID: "assignment-2", eventHandler: {})
        XCTAssertEqual(store.count, 0)
        let notification = notificationCenter.requests.last
        XCTAssertNotNil(notification)
        XCTAssertEqual(notification?.content.title, "Handed in")
        XCTAssertEqual(notification?.content.body, "some assignmentName")
        XCTAssertEqual(notification?.routeURL?.absoluteString, "/courses/1/assignments/2")
        // The page of the upload says it already.
        drainMainQueue()
        XCTAssertEqual(page.snackBarOnScreen().visibleSnack, nil)
        XCTAssertTrue(fileManager.fileExists(atPath: oneURL.path))
        XCTAssertTrue(fileManager.fileExists(atPath: twoURL.path))
    }

    func testSubmissionWhenServerLeavesOutAFileShouldKeepAllFiles() throws {
        LoginSession.add(currentSession)
        let file = try makeUploadedFile(of: currentSession)
        let otherFile = try makeUploadedFile(of: currentSession)
        otherFile.id = "2"
        otherFile.taskID = nil
        try context.save()
        let answer = { (attachments: [APIFile]?) in
            for ids in [["1", "2"], ["2", "1"]] {
                self.api.mock(self.makeSubmissionRequest(fileIDs: ids), value: .make(attachments: attachments))
            }
        }

        // WHEN
        answer([.make(id: "7")])
        manager.urlSession(manager.backgroundSession, task: makeTask(id: "1"), didCompleteWithError: nil)
        // THEN
        for file in [file, otherFile] {
            XCTAssertEqual(file.missingFiles, MissingFiles(arrived: 1, sent: 2, name: nil))
            XCTAssertEqual(file.failureText(in: [file, otherFile]), "1 of 2 files arrived. All are still here.")
            XCTAssertEqual(file.isUploading, false)
            // So that the next try sends all of them
            XCTAssertEqual(file.id, nil)
        }
        XCTAssertEqual(notificationCenter.requests.map(\.content.title), ["Handed in, but one file is missing"])
        XCTAssertEqual(notificationCenter.requests.last?.content.body, "1 of 2 files arrived. All are still here.")

        // WHEN the server has taken both, one of them as a copy
        file.id = "1"
        file.taskID = "1"
        file.uploadError = nil
        otherFile.id = "2"
        otherFile.uploadError = nil
        try context.save()
        answer([.make(id: "2"), .make(id: "8")])
        manager.urlSession(manager.backgroundSession, task: makeTask(id: "1"), didCompleteWithError: nil)
        // THEN
        XCTAssertEqual(context.fetch() as [File], [])
        XCTAssertEqual(notificationCenter.requests.map(\.content.body), ["Your assignment is handed in."])
    }

    func testSubmissionShouldUseLoginOfPersonWhoStartedUpload() throws {
        let starter = LoginSession.make(accessToken: "some token 1", userID: "42")
        let file = try makeUploadedFile(of: starter)
        LoginSession.add(starter)
        var usedLogin: String?
        API(starter).mock(makeSubmissionRequest(fileIDs: ["1"])) { request in
            usedLogin = request.value(forHTTPHeaderField: HttpHeader.authorization)
            return (.make(), nil, nil)
        }

        // WHEN the upload ends after another person has logged in
        showOtherPerson()
        manager.urlSession(manager.backgroundSession, task: makeTask(id: "1"), didCompleteWithError: nil)

        // THEN
        XCTAssertEqual(usedLogin, "Bearer some token 1")
        XCTAssertTrue(context.isObjectDeleted(file))
    }

    func testUploadAddressThatComesAfterLogoutShouldNotSaveTheFileAgain() throws {
        let file = try manager.add(url: url, batchID: "assignment-2")
        let request = api.mock(
            PostFileUploadTargetRequest(
                context: .submission(courseID: "1", assignmentID: "2", comment: nil),
                body: .init(name: url.lastPathComponent, on_duplicate: .rename, parent_folder_path: nil, size: file.size)
            ),
            error: NSError.internalError()
        )
        request.suspend()
        manager.upload(batch: "assignment-2", to: .submission(courseID: "1", assignmentID: "2", comment: nil))

        // WHEN
        UnsentWork.remove(of: currentSession, env: environment)
        request.resume()
        // THEN
        XCTAssertEqual(context.fetch() as [File], [])
        XCTAssertEqual(notificationCenter.requests, [])
    }

    func testNoticeOfFailedSubmissionShouldGoWhenItHasArrived() throws {
        let starter = LoginSession.make(accessToken: "some token 1", userID: "42", userName: "some name")
        LoginSession.add(starter)
        showOtherPerson()
        _ = try makeUploadedFile(of: starter)

        // WHEN the server does not take it
        API(starter).mock(makeSubmissionRequest(fileIDs: ["1"]), error: NSError.internalError())
        manager.urlSession(manager.backgroundSession, task: makeTask(id: "1"), didCompleteWithError: nil)
        // THEN
        XCTAssertEqual(notificationCenter.requests.last?.content.body, "some name has an assignment that is not handed in.")

        // WHEN it takes it later
        API(starter).mock(makeSubmissionRequest(fileIDs: ["1"]), value: .make())
        let file = try XCTUnwrap((context.fetch() as [File]).first)
        file.taskID = "1"
        try context.save()
        manager.urlSession(manager.backgroundSession, task: makeTask(id: "1"), didCompleteWithError: nil)
        // THEN
        XCTAssertEqual(notificationCenter.requests.map(\.content.title), ["Handed in"])
    }

    func testNoticeForClosedChildViewShouldNameTheParent() throws {
        let parent = LoginSession.make(accessToken: "some token 1", userID: "42", userName: "some name")
        LoginSession.add(parent)
        let file = try makeUploadedFile(of: parent.childView(of: .make(id: "7")))

        // WHEN
        manager.complete(file: file, error: NSError.internalError())
        try context.save()
        // THEN
        XCTAssertEqual(notificationCenter.requests.last?.content.body, "some name has an assignment that is not handed in.")

        // WHEN the parent's own work arrives, and the one from the child's view still waits
        manager.removeNoticeIfAllHasArrived(of: File.User(session: parent))
        // THEN
        XCTAssertEqual(notificationCenter.requests.count, 1)
    }

    func testSubmissionWhenPersonWhoStartedUploadHasLoggedOutShouldFail() throws {
        let starter = LoginSession.make(accessToken: "some token 1", userID: "42")
        let file = try makeUploadedFile(of: starter)
        var isSent = false
        API(starter).mock(makeSubmissionRequest(fileIDs: ["1"])) { _ in
            isSent = true
            return (.make(), nil, nil)
        }

        showOtherPerson()
        manager.urlSession(manager.backgroundSession, task: makeTask(id: "1"), didCompleteWithError: nil)

        context.refresh(file, mergeChanges: true)
        XCTAssertEqual(isSent, false)
        XCTAssertEqual(file.uploadError, "You logged out before your work was handed in. Hand it in again.")
        XCTAssertEqual(file.id, "1")
        XCTAssertEqual(notificationCenter.requests.last?.content.title, "Not handed in")
    }

    func testFailedSubmissionNotification() throws {
        let file = context.insert() as File
        file.filename = "file"
        file.uploadError = nil
        file.taskID = "1"
        file.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
        try context.save()
        let task = manager.backgroundSession.dataTask(with: URLRequest(url: .make()))
        task.taskID = "1"
        manager.urlSession(manager.backgroundSession, task: task, didCompleteWithError: NSError.instructureError("invalid request"))
        let notification = notificationCenter.requests.last
        XCTAssertNotNil(notification)
        XCTAssertEqual(notification?.content.title, "Not handed in")
        XCTAssertEqual(notification?.content.body, "Open the app and try again.")
        XCTAssertEqual(notification?.routeURL?.absoluteString, "/courses/1/assignments/2")
    }

    func test_complete_whenTheTeacherHasChangedTheKindsOfFiles_shouldAskForThemAndSayWhy() throws {
        let file = try makeUploadedFile(of: currentSession)
        file.localFileURL = URL(fileURLWithPath: "/some name.txt")
        try context.save()
        Assignment.make(from: .make(allowed_extensions: ["txt"], id: "2"), in: databaseClient)
        let error = NSError.instructureError("some text of the server", code: HttpError.badRequest)
        let request = GetAssignment(courseID: "1", assignmentID: "2", include: [.submission])

        // WHEN the assignment still takes it
        api.mock(request, value: .make(allowed_extensions: ["txt"], id: "2"))
        manager.complete(file: file, error: error, step: .uploadAddress)
        drainMainQueue()
        // THEN
        XCTAssertEqual(KeptReason(uploadError: file.uploadError), nil)

        // WHEN it does not
        api.mock(request, value: .make(allowed_extensions: ["pdf"], id: "2"))
        manager.complete(file: file, error: error, step: .uploadAddress)
        // THEN
        waitUntil(5, shouldFail: true) {
            context.refresh(file, mergeChanges: true)
            return KeptReason(uploadError: file.uploadError) == .wrongKindOfFile
        }
    }

    func testReasonShouldComeFromTheNumberOfTheFaultAndTheAssignment() throws {
        let file = try makeUploadedFile(of: currentSession)
        file.localFileURL = URL(fileURLWithPath: "/some name.TXT")
        let assignment = Assignment.make(from: .make(id: "2", submission: .make(attempt: 2, user_id: "1")), in: databaseClient)
        let reason = { [manager] (code: Int, step: TelemetryScrubber.Step) in
            manager.reason(for: NSError.instructureError("some text of the server", code: code), step: step, of: file)
        }

        // WHEN nothing is known about the assignment
        XCTAssertEqual(reason(HttpError.tooLarge, .fileUpload), .tooLarge)
        XCTAssertEqual(reason(HttpError.forbidden, .submission), nil)
        XCTAssertEqual(reason(HttpError.badRequest, .uploadAddress), nil)

        // WHEN it takes only other files
        assignment.allowedExtensions = ["pdf"]
        try databaseClient.save()
        XCTAssertEqual(reason(HttpError.badRequest, .uploadAddress), .wrongKindOfFile)
        XCTAssertEqual(reason(HttpError.badRequest, .fileUpload), .wrongKindOfFile)
        XCTAssertEqual(reason(HttpError.unexpected, .uploadAddress), nil)
        assignment.allowedExtensions = ["pdf", "txt"]
        try databaseClient.save()
        XCTAssertEqual(reason(HttpError.badRequest, .uploadAddress), nil)

        // WHEN it is closed
        assignment.lockAt = Clock.now - 60
        try databaseClient.save()
        XCTAssertEqual(reason(HttpError.forbidden, .submission), .closedAssignment)
        // The server leads to another page then, and that is no answer that the app can read.
        XCTAssertEqual(reason(HttpError.unexpected, .submission), .closedAssignment)
        XCTAssertEqual(manager.reason(for: NSError(domain: NSURLErrorDomain, code: 42), step: .submission, of: file), nil)

        // WHEN all attempts are used
        assignment.allowedAttempts = 2
        try databaseClient.save()
        XCTAssertEqual(reason(HttpError.badRequest, .submission), .noAttemptsLeft)

        // WHEN another account is open
        showOtherPerson()
        XCTAssertEqual(reason(HttpError.forbidden, .uploadAddress), nil)
    }

    func testCompleteShouldSaveTheReasonThatTheAppKnows() throws {
        let file = try makeUploadedFile(of: currentSession)

        manager.complete(file: file, error: NSError.instructureError("some text of the server", code: HttpError.tooLarge))

        XCTAssertEqual(file.uploadError, "The file is too large.")
    }

    // MARK: - Refused uploads

    func test_upload_whenServerRefusesTheFile_shouldSaveTheWordsOfTheApp() throws {
        let refused = "The file could not be uploaded. It is still here."
        let page = Data("<html><body>some page</body></html>".utf8)
        let xml = Data("<Error><Code>AccessDenied</Code></Error>".utf8)

        // WHEN the server has a fault and answers with a web page
        XCTAssertEqual(try uploadError(status: 500, body: page), refused)
        // WHEN it refuses without a body
        XCTAssertEqual(try uploadError(status: 400, body: nil), refused)
        // WHEN another file server refuses in XML
        XCTAssertEqual(try uploadError(status: 403, body: xml), refused)
        // WHEN it takes the file, but nobody can read the answer
        XCTAssertEqual(try uploadError(status: 200, body: page), refused)
        XCTAssertEqual(try uploadError(status: 201, body: nil), refused)
        // WHEN it leads to another address, and nothing comes from there
        XCTAssertEqual(try uploadError(status: 302, body: nil), refused)
        // WHEN it is away
        XCTAssertEqual(try uploadError(status: 503, body: page), NSError.noAnswerText)
    }

    func test_upload_whenFileIsTooLarge_shouldSaySoForAllKindsOfWork() throws {
        for work in [
            FileUploadContext.submission(courseID: "1", assignmentID: "2", comment: nil),
            .submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil),
            .context(.currentUser)
        ] {
            XCTAssertEqual(try uploadError(status: 413, body: nil, context: work), "The file is too large.")
        }
    }

    func test_upload_whenFileIsNotPartOfAWork_shouldNotSayThatItIsStillHere() throws {
        XCTAssertEqual(try uploadError(status: 500, body: nil, context: .context(.currentUser)), "Failed to upload")
    }

    func test_upload_whenServerTakesTheFile_shouldHaveNoError() throws {
        let answer = try encoder.encode(APIFile.make(id: "42"))

        XCTAssertEqual(try uploadError(status: 201, body: answer, context: .context(.currentUser)), nil)
    }

    func test_upload_whenAnswerComesInTwoPieces_shouldHaveTheNumberOfTheFile() throws {
        let file = try makeUploadedFile(of: currentSession)
        file.id = nil
        file.context = .context(.currentUser)
        try context.save()
        let answer = try encoder.encode(APIFile.make(id: "42"))
        let task = manager.backgroundSession.dataTask(with: URLRequest(url: .make()))
        task.taskID = "1"

        manager.urlSession(manager.backgroundSession, dataTask: task, didReceive: answer.prefix(10))
        context.refresh(file, mergeChanges: true)
        XCTAssertEqual(file.uploadError, nil)
        XCTAssertEqual(file.taskID, "1")
        manager.urlSession(manager.backgroundSession, dataTask: task, didReceive: answer.dropFirst(10))
        manager.urlSession(manager.backgroundSession, task: task, didCompleteWithError: nil)

        context.refresh(file, mergeChanges: true)
        XCTAssertEqual(file.id, "42")
        XCTAssertEqual(file.uploadError, nil)
        XCTAssertEqual(file.taskID, nil)
    }

    func test_upload_whenConnectionBreaksAfterTheAnswer_shouldCountAsArrived() throws {
        let file = try makeUploadedFile(of: currentSession)
        file.id = nil
        file.context = .context(.currentUser)
        try context.save()
        let task = manager.backgroundSession.dataTask(with: URLRequest(url: .make()))
        task.taskID = "1"

        manager.urlSession(manager.backgroundSession, dataTask: task, didReceive: try encoder.encode(APIFile.make(id: "42")))
        manager.urlSession(manager.backgroundSession, task: task, didCompleteWithError: URLError(.networkConnectionLost))

        context.refresh(file, mergeChanges: true)
        XCTAssertEqual(file.id, "42")
        XCTAssertEqual(file.uploadError, nil)
        XCTAssertEqual(file.taskID, nil)
    }

    private func uploadError(
        status: Int,
        body: Data?,
        context uploadContext: FileUploadContext = .submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil)
    ) throws -> String? {
        let file = try makeUploadedFile(of: currentSession)
        file.id = nil
        file.context = uploadContext
        try context.save()
        let response = HTTPURLResponse(url: .make(), statusCode: status, httpVersion: nil, headerFields: nil)
        let task = manager.backgroundSession.dataTask(with: URLRequest(url: .make()))
        task.taskID = "1"

        if let body { manager.didReceive(body, from: task, response: response) }
        manager.didComplete(task, response: response, error: nil)

        context.refresh(file, mergeChanges: true)
        defer {
            context.delete(file)
            try? context.save()
        }
        XCTAssertEqual(file.taskID, nil)
        return file.uploadError
    }

    // MARK: - Notices

    func testFailedNotification() throws {
        manager.localNotifications.sendFailedNotification()
        let notification = notificationCenter.requests.last
        XCTAssertNotNil(notification)
        XCTAssertEqual(notification?.content.title, "The file was not sent")
        XCTAssertEqual(notification?.content.body, "Open the app and try again.")
    }

    func testCompleteWhenCopyIsGoneShouldForgetTheRecordBesideIt() throws {
        // The other tests leave files in the same folder, and those come back too.
        let batchID = Foundation.UUID().uuidString
        let file = try manager.add(url: url, batchID: batchID)
        file.context = .context(Context(.course, id: "1"))
        file.id = "some id"
        try context.save()
        try UnsentWorkFolder.shared.remove(XCTUnwrap(file.localFileURL))

        manager.complete(file: file, error: nil)
        context.delete(file)
        try context.save()
        UnsentWorkFolder.shared.restoreLostRecords(in: context)

        let files: [File] = context.fetch()
        XCTAssertEqual(files.filter { $0.batchID == batchID }, [])
    }

    func testCompleteShouldKeepTheCopyOnlyOfTheFileOfAComment() throws {
        // With the one ID of the other tests, both copies would be the same file.
        UUID.reset()
        let batchID = Foundation.UUID().uuidString
        let file = try manager.add(url: url, batchID: batchID)
        file.context = .submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil)
        let otherFile = try manager.add(url: url, batchID: Foundation.UUID().uuidString)
        otherFile.context = .context(Context(.course, id: "1"))
        let copies = try [file, otherFile].map { try XCTUnwrap($0.localFileURL?.path) }
        for file in [file, otherFile] {
            file.id = "some id"
            manager.complete(file: file, error: nil)
        }
        XCTAssertEqual(copies.map(FileManager.default.fileExists(atPath:)), [true, false])

        // WHEN the comment has arrived
        manager.removeSentComment(batchID: batchID)
        // THEN
        XCTAssertEqual(copies.map(FileManager.default.fileExists(atPath:)), [false, false])
        XCTAssertEqual((context.fetch() as [File]).filter { $0.batchID == batchID }, [])
    }

    func testCancelWorkShouldDeleteOnlyTheFilesOfItsPerson() throws {
        let owner = LoginSession.make(accessToken: "some token 1", userID: "42")
        let file = try makeUploadedFile(of: owner)
        showOtherPerson()
        let otherFile = try makeUploadedFile(of: XCTUnwrap(environment.currentSession))
        XCTAssertEqual(manager.isOfOpenAccount(file), false)
        XCTAssertEqual(manager.isOfOpenAccount(otherFile), true)

        manager.cancel(workOf: file)

        XCTAssertEqual(context.fetch() as [File], [otherFile])
    }

    func testCancelBatchID() throws {
        let batchID = "1"
        let one = context.insert() as File
        one.filename = "one"
        one.batchID = batchID
        one.setUser(session: currentSession)
        let two = context.insert() as File
        two.filename = "two"
        two.batchID = batchID
        two.setUser(session: currentSession)
        two.taskID = "2"
        try context.save()
        let task = manager.backgroundSession.dataTask(with: URL(string: "https://canvas.instructure.com")!)
        task.taskID = "1"
        task.resume()
        manager.cancel(batchID: batchID)
        let store = manager.subscribe(batchID: batchID, eventHandler: {})
        XCTAssertEqual(store.count, 0)
    }

    func testSessionTaskDidSendBodyData() throws {
        let file = context.insert() as File
        file.filename = "filename"
        file.taskID = "1"
        file.size = 101
        file.bytesSent = 0
        try context.save()
        let task = manager.backgroundSession.dataTask(with: .make())
        task.taskID = "1"
        manager.urlSession(
            manager.backgroundSession,
            task: task,
            didSendBodyData: 0,
            totalBytesSent: 10,
            totalBytesExpectedToSend: 100
        )
        context.refresh(file, mergeChanges: true)
        XCTAssertEqual(file.size, 100)
        XCTAssertEqual(file.bytesSent, 10)
    }

    func testSessionDidFinishEventsForBackgroundURLSession() {
        let expectation = XCTestExpectation(description: "completion handler called")
        manager.completionHandler = expectation.fulfill
        manager.urlSessionDidFinishEvents(forBackgroundURLSession: manager.backgroundSession)
        wait(for: [expectation], timeout: 1.0)
    }

    func testMarkInterruptedSubmissionAsFailed() {
        // Without any submissions the assignment's submissionState will be .unsubmitted
        let assignment = Assignment.save(.make(id: ID("testAssignmentID")), in: context, updateSubmission: false, updateScoreStatistics: false)
        let file = File(context: context)
        file.batchID = "assignment-testAssignmentID"
        file.id = "uploadedToFileServerID"
        file.context = .submission(courseID: "1", assignmentID: "testAssignmentID", comment: nil)
        file.filename = "testFileName"
        file.setUser(session: environment.currentSession!)
        XCTAssertNoThrow(try context.save())
        XCTAssertNil(file.uploadError)

        manager.cleanupDanglingFiles(assignment: assignment)

        XCTAssertNotNil(file.uploadError)
        XCTAssertEqual(file.id, "uploadedToFileServerID")
    }

    func test_deleteFromFailedHandIn_shouldLetTheOthersWaitOnlyAfterTheLastFault() throws {
        let uploaded = try makeUploadedFile(of: currentSession)
        let tooLarge = try makeUploadedFile(of: currentSession)
        let wrongKind = try makeUploadedFile(of: currentSession)
        [uploaded, tooLarge, wrongKind].forEach { $0.taskID = nil }
        [tooLarge, wrongKind].forEach { $0.id = nil }
        tooLarge.uploadError = KeptReason.tooLarge.text
        wrongKind.uploadError = KeptReason.wrongKindOfFile.text
        try context.save()

        // WHEN
        manager.delete(tooLarge, fromFailedHandIn: [uploaded, tooLarge, wrongKind])
        // THEN the other wrong one is still there
        XCTAssertEqual(wrongKind.uploadError, "The assignment does not take this kind of file.")
        XCTAssertEqual(uploaded.waitsForAnotherFile, false)

        // WHEN
        manager.delete(wrongKind, fromFailedHandIn: [uploaded, wrongKind])
        // THEN
        XCTAssertEqual(uploaded.waitsForAnotherFile, true)
        XCTAssertEqual(uploaded.id, "1")
        waitUntil(5, shouldFail: true) {
            context.refreshAllObjects()
            return (context.fetch() as [File]).filter { $0.batchID == "assignment-2" } == [uploaded]
        }
    }

    func test_deleteFromFailedHandIn_whenTheFaultWasTheUpload_shouldLetTheOthersWait() throws {
        let uploaded = try makeUploadedFile(of: currentSession)
        let failed = try makeUploadedFile(of: currentSession)
        [uploaded, failed].forEach { $0.taskID = nil }
        failed.id = nil
        failed.uploadError = "some error"
        try context.save()

        manager.delete(failed, fromFailedHandIn: [uploaded, failed])

        XCTAssertEqual(uploaded.waitsForAnotherFile, true)
    }

    func test_cleanup_whenFileWaitsForAnotherOne_shouldNotCallItFailed() throws {
        let assignment = Assignment.save(.make(id: ID("2")), in: context, updateSubmission: false, updateScoreStatistics: false)
        let uploaded = try makeUploadedFile(of: currentSession)
        uploaded.taskID = nil
        let tooLarge = try makeUploadedFile(of: currentSession)
        tooLarge.taskID = nil
        tooLarge.id = nil
        tooLarge.uploadError = KeptReason.tooLarge.text
        try context.save()

        manager.deleteFilesToReplace(in: [uploaded, tooLarge])
        waitUntil(5, shouldFail: true) {
            context.refreshAllObjects()
            return (context.fetch() as [File]).filter { $0.batchID == "assignment-2" }.count == 1
        }
        manager.cleanupDanglingFiles(assignment: assignment)

        XCTAssertEqual(uploaded.uploadError, nil)
        XCTAssertEqual(uploaded.id, "1")
        XCTAssertEqual(uploaded.waitsForAnotherFile, true)
    }

    func test_cleanup_whenAnotherFileHasFailed_shouldLeaveTheUploadedOneAsItIs() throws {
        let assignment = Assignment.save(.make(id: ID("2")), in: context, updateSubmission: false, updateScoreStatistics: false)
        let uploaded = try makeUploadedFile(of: currentSession)
        uploaded.taskID = nil
        let failed = try makeUploadedFile(of: currentSession)
        failed.taskID = nil
        failed.id = nil
        failed.uploadError = "some error"
        try context.save()

        manager.cleanupDanglingFiles(assignment: assignment)

        XCTAssertEqual(uploaded.uploadError, nil)
        XCTAssertEqual(uploaded.id, "1")
        XCTAssertEqual(failed.uploadError, "some error")
    }

    func testDeleteAlreadyUploadedFiles() {
        // Setup assignment received from the API
        let apiFile = APIFile.make(id: "uploadedID")
        let apiSubmission = APISubmission.make(attachments: [apiFile])
        let apiAssignment = Assignment.save(.make(id: ID("testAssignmentID"), submission: apiSubmission), in: context, updateSubmission: true, updateScoreStatistics: false)

        // Create a binary file to check if it gets deleted
        let fileManager = FileManager.default
        let binaryURL = URL.Directories.temporary.appendingPathComponent("binaryURL.txt")
        XCTAssertNoThrow(try "one".write(to: binaryURL, atomically: false, encoding: .utf8))
        XCTAssertTrue(fileManager.fileExists(atPath: binaryURL.path))

        // Simulate already uploaded file dangling in the DB
        let localFile = File(context: context)
        localFile.batchID = "assignment-testAssignmentID"
        localFile.id = "uploadedID"
        localFile.filename = "testFileName"
        localFile.localFileURL = binaryURL
        localFile.setUser(session: environment.currentSession!)
        XCTAssertFalse(localFile.isFault)

        manager.cleanupDanglingFiles(assignment: apiAssignment)

        XCTAssertTrue(localFile.isFault)
        XCTAssertFalse(fileManager.fileExists(atPath: binaryURL.path))
    }

    func testCleanupWhenServerHasTheWorkShouldDeleteItAlsoAfterAnError() throws {
        let assignment = Assignment.save(
            .make(id: ID("2"), submission: .make(attachments: [.make(id: "1")])),
            in: context, updateSubmission: true, updateScoreStatistics: false
        )
        let file = try makeUploadedFile(of: currentSession)
        file.taskID = nil
        file.uploadError = "some error"
        try context.save()

        manager.cleanupDanglingFiles(assignment: assignment)

        XCTAssertEqual((context.fetch() as [File]).filter { $0.batchID == "assignment-2" }, [])
    }

    func test_cleanup_whenAssignmentNowTakesThisKindOfFile_shouldLetThePersonTryAgain() throws {
        let assignment = Assignment.save(.make(id: ID("2")), in: context, updateSubmission: false, updateScoreStatistics: false)
        let file = try makeUploadedFile(of: currentSession)
        file.id = nil
        file.taskID = nil
        file.localFileURL = URL(fileURLWithPath: "/some name.TXT")
        file.uploadError = KeptReason.wrongKindOfFile.text

        // WHEN it still takes only other files
        assignment.allowedExtensions = ["pdf"]
        try context.save()
        manager.cleanupDanglingFiles(assignment: assignment)
        // THEN
        XCTAssertEqual(file.canBeSentAgain, false)

        // WHEN the teacher has added this kind
        assignment.allowedExtensions = ["pdf", "txt"]
        try context.save()
        manager.cleanupDanglingFiles(assignment: assignment)
        // THEN
        XCTAssertEqual(file.uploadError, "The file could not be uploaded. It is still here.")
        XCTAssertEqual(file.canBeSentAgain, true)
    }

    func testCleanupWhenAssignmentIsOpenAgainShouldLetThePersonTryAgain() throws {
        let assignment = Assignment.save(.make(id: ID("2")), in: context, updateSubmission: false, updateScoreStatistics: false)
        let file = try makeUploadedFile(of: currentSession)
        file.taskID = nil
        file.uploadError = KeptReason.closedAssignment.text

        // WHEN it is still closed
        assignment.lockAt = Clock.now - 60
        try context.save()
        manager.cleanupDanglingFiles(assignment: assignment)
        // THEN
        XCTAssertEqual(file.uploadError, KeptReason.closedAssignment.text)

        // WHEN the teacher gives more time
        assignment.lockAt = Clock.now + 60
        manager.cleanupDanglingFiles(assignment: assignment)
        // THEN
        XCTAssertEqual(file.uploadError, "The submission did not arrive. The file is still here.")
        XCTAssertEqual(file.id, "1")

        // WHEN there are more attempts
        file.uploadError = KeptReason.noAttemptsLeft.text
        manager.cleanupDanglingFiles(assignment: assignment)
        // THEN
        XCTAssertEqual(file.uploadError, "The submission did not arrive. The file is still here.")
    }

    func testCleanupWhenAnotherFileIsOnItsWayShouldChangeNothing() throws {
        let assignment = Assignment.save(.make(id: ID("2")), in: context, updateSubmission: false, updateScoreStatistics: false)
        let readyFile = try makeUploadedFile(of: currentSession)
        readyFile.taskID = nil
        let nextFile = try makeUploadedFile(of: currentSession)
        nextFile.id = nil
        try context.save()

        manager.cleanupDanglingFiles(assignment: assignment)

        XCTAssertEqual(readyFile.id, "1")
        XCTAssertEqual(readyFile.uploadError, nil)
    }

    func testFileUploadAnnouncementMapping() {
        let uploadedFile = File.save(.make(id: "uploadedID"), in: context)
        let failedFile = File.save(.make(id: "nil"), in: context)
        failedFile.id = nil
        failedFile.uploadError = "Upload failed."

        XCTAssertEqual(
            [uploadedFile].uploadCompletionAnnouncement,
            "1 file uploaded successfully."
        )
        XCTAssertEqual(
            [uploadedFile, uploadedFile].uploadCompletionAnnouncement,
            "2 files uploaded successfully."
        )
        XCTAssertEqual(
            [failedFile].uploadCompletionAnnouncement,
            "1 file failed to upload."
        )
        XCTAssertEqual(
            [failedFile, failedFile].uploadCompletionAnnouncement,
            "2 files failed to upload."
        )
        XCTAssertEqual(
            [failedFile, failedFile, uploadedFile].uploadCompletionAnnouncement,
            "1 file uploaded successfully. 2 files failed to upload."
        )
    }

    // MARK: - Mocks

    private func showOtherPerson() {
        let session = LoginSession.make(accessToken: "some token 2", userID: "43")
        environment.currentSession = session
        environment.api = API(session)
    }

    private func makeUploadedFile(of session: LoginSession) throws -> File {
        let file = context.insert() as File
        file.filename = "some filename"
        file.batchID = "assignment-2"
        file.id = "1"
        file.taskID = "1"
        file.setUser(session: session)
        file.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
        try context.save()
        return file
    }

    private func makeTask(id: String) -> URLSessionTask {
        let task = manager.backgroundSession.dataTask(with: URLRequest(url: .make()))
        task.taskID = id
        return task
    }

    private func makeSubmissionRequest(fileIDs: [String]) -> CreateSubmissionRequest {
        CreateSubmissionRequest(
            context: .course("1"),
            assignmentID: "2",
            body: .init(submission: .init(text_comment: nil, group_comment: nil, submission_type: .online_upload, file_ids: fileIDs))
        )
    }

    private func mockSubmission(courseID: String, assignmentID: String, fileIDs: [String], comment: String? = nil, taskID: String, accessToken: String? = nil) {
        let submission = CreateSubmissionRequest.Body.Submission(
            text_comment: comment,
            group_comment: nil,
            submission_type: .online_upload,
            body: nil,
            url: nil,
            file_ids: fileIDs,
            media_comment_id: nil,
            media_comment_type: nil
        )
        let submissionRequest = CreateSubmissionRequest(
            context: .course(courseID),
            assignmentID: assignmentID,
            body: .init(submission: submission)
        )
        API(currentSession).mock(submissionRequest, value: .make() /*, taskDescription: taskID */)
    }

    @discardableResult
    private func mockTarget(name: String, size: Int, context: FileUploadContext) -> FileUploadTarget {
        let body = PostFileUploadTargetRequest.Body(name: name, on_duplicate: .rename, parent_folder_id: nil, size: size)
        let target = FileUploadTarget.make()
        api.mock(PostFileUploadTargetRequest(context: context, body: body), value: target)
        return target
    }

    @discardableResult
    private func mockUpload(fileURL: URL, target: FileUploadTarget, taskID: String = "1") -> APIMock {
        let requestable = PostFileUploadRequest(fileURL: fileURL, target: target)
        return API(baseURL: target.upload_url, urlSession: manager.backgroundSession)
            .mock(requestable, value: .make() /*, taskDescription: taskID */)
    }
}
