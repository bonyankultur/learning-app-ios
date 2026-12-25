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

import XCTest
@testable import Core
import TestsFoundation

class UploadFileCommentTests: CoreTestCase {
    lazy var upload = UploadFileComment(env: environment, courseID: "1", assignmentID: "2", userID: "3", isGroup: false, batchID: "5", attempt: nil)
    var comment: SubmissionComment?
    var error: Error?
    var called: XCTestExpectation?

    override func setUp() {
        super.setUp()
        UUID.mock("zzxxzz")
        upload.callback = { [weak self] (comment, error) in
            self?.comment = comment
            self?.error = error
            self?.called?.fulfill()
        }
    }

    override func tearDown() {
        UUID.reset()
        super.tearDown()
    }

    func testCancel() {
        XCTAssertNoThrow(upload.cancel())
    }

    func testFetch() {
        upload.fetch(upload.callback)
        XCTAssert(upload.env === environment)
    }

    func testSavePlaceholderError() {
        environment.currentSession = nil
        upload.savePlaceholder()
        XCTAssertNotNil(error)
    }

    func testPutCommentError() {
        api.mock(PutSubmissionGradeRequest(
            courseID: upload.courseID,
            assignmentID: upload.assignmentID,
            userID: upload.userID,
            body: .init(comment: .init(fileIDs: ["2"], forGroup: upload.isGroup, attempt: nil), submission: nil)
        ), error: NSError.internalError())
        upload.putComment(fileIDs: ["2"])
        XCTAssertNotNil(error)
    }

    func testUploadError() throws {
        let context = UploadManager.shared.viewContext
        let file = File.make(batchID: "5", removeID: true, session: currentSession, in: context)
        api.mock(PutSubmissionGradeRequest(
            courseID: upload.courseID,
            assignmentID: upload.assignmentID,
            userID: upload.userID,
            body: .init(comment: .init(fileIDs: ["2"], forGroup: upload.isGroup, attempt: nil), submission: nil)
        ), value: APISubmission.make(
            submission_comments: [ APISubmissionComment.make() ]
        ))
        let called = self.expectation(description: "error callback was called")
        called.assertForOverFulfill = false
        upload.fetch { comment, error in
            XCTAssertNil(comment)
            XCTAssertNotNil(error)
            called.fulfill()
        }
        file.uploadError = "doh"
        try context.save()
        wait(for: [called], timeout: 1)
    }

    func testSuccess() throws {
        let context = UploadManager.shared.viewContext
        let file = File.make(batchID: "5", removeID: true, session: currentSession, in: context)
        api.mock(PutSubmissionGradeRequest(
            courseID: upload.courseID,
            assignmentID: upload.assignmentID,
            userID: upload.userID,
            body: .init(comment: .init(fileIDs: ["1"], forGroup: upload.isGroup, attempt: nil), submission: nil)
        ), value: APISubmission.make(
            submission_comments: [ APISubmissionComment.make() ]
        ))
        let called = self.expectation(description: "success callback was called")
        upload.fetch { comment, error in
            XCTAssertNotNil(comment)
            XCTAssertNil(error)
            called.fulfill()
        }
        file.id = "1"
        try context.save()
        wait(for: [called], timeout: 1)
    }

    func test_fetch_whenNightlyDownloadIsRunning_shouldKeepTheCommentForThePersonOnTheScreen() throws {
        let otherAccount = LoginSession.make(userID: "some other id")
        environment.userDidLogin(session: currentSession)
        environment.userDidLogin(session: otherAccount, isSilent: true)
        let url = URL.Directories.temporary.appendingPathComponent("UploadFileCommentTests.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        try environment.uploadManager.add(url: url, batchID: "5")

        // WHEN
        upload.fetch(upload.callback)
        // THEN
        XCTAssertEqual(error?.localizedDescription, "This is not possible right now. Try again in a while.")
        XCTAssertEqual((environment.uploadManager as? MockUploadManager)?.uploadWasCalled, false)
        XCTAssertEqual(unsentComments, [])

        // WHEN the download has ended
        environment.userDidLogin(session: currentSession)
        // THEN
        XCTAssertEqual(unsentComments, [UnsentComment(batchID: "5", attempt: nil)])
    }

    private var unsentComments: [UnsentComment] {
        environment.uploadManager.unsentComments(courseID: "1", assignmentID: "2", userID: "3")
    }

    func testFailureOfLastRequestShouldRemovePlaceholderAndAllowRetry() throws {
        let context = UploadManager.shared.viewContext
        let file = File.make(batchID: "5", removeID: true, session: currentSession, in: context)
        file.context = upload.uploadContext
        try context.save()
        let request = PutSubmissionGradeRequest(
            courseID: upload.courseID,
            assignmentID: upload.assignmentID,
            userID: upload.userID,
            body: .init(comment: .init(fileIDs: ["1"], forGroup: upload.isGroup, attempt: nil), submission: nil)
        )

        // WHEN the file has arrived, but the comment has not
        api.mock(request, error: NSError.instructureError("some error"))
        let failed = expectation(description: "failure callback was called")
        upload.fetch { comment, error in
            XCTAssertNil(comment)
            XCTAssertEqual(error?.localizedDescription, "some error")
            failed.fulfill()
        }
        file.id = "1"
        try context.save()
        wait(for: [failed], timeout: 1)
        // THEN
        XCTAssertEqual((databaseClient.fetch() as [SubmissionComment]).count, 0)
        XCTAssertEqual(
            environment.uploadManager.unsentComments(courseID: "1", assignmentID: "2", userID: "3"),
            [UnsentComment(batchID: "5", attempt: nil)]
        )

        // WHEN the same batch goes out again
        api.mock(getSubmission, value: .make(submission_comments: []))
        api.mock(request, value: APISubmission.make(submission_comments: [ APISubmissionComment.make() ]))
        let sent = expectation(description: "success callback was called")
        UploadFileComment(env: environment, courseID: "1", assignmentID: "2", userID: "3", isGroup: false, batchID: "5", attempt: nil).fetch { comment, error in
            XCTAssertNotNil(comment)
            XCTAssertNil(error)
            sent.fulfill()
        }
        wait(for: [sent], timeout: 1)
        // THEN
        XCTAssertEqual((databaseClient.fetch() as [SubmissionComment]).count, 1)
        XCTAssertEqual(environment.uploadManager.unsentComments(courseID: "1", assignmentID: "2", userID: "3"), [])
    }

    func test_retry_whenServerHasTheComment_shouldNotSendItAgain() throws {
        let context = UploadManager.shared.viewContext
        let file = File.make(batchID: "5", session: currentSession, in: context)
        file.id = "7"
        file.context = upload.uploadContext
        file.uploadError = "some error"
        try context.save()
        var isSent = false
        api.mock(PutSubmissionGradeRequest(
            courseID: "1",
            assignmentID: "2",
            userID: "3",
            body: .init(comment: .init(fileIDs: ["7"], forGroup: false, attempt: nil), submission: nil)
        )) { _ in
            isSent = true
            return (.make(), nil, nil)
        }

        // WHEN there is no answer
        api.mock(getSubmission, error: NSError.instructureError("some other error"))
        upload.fetch(upload.callback)
        // THEN
        XCTAssertEqual(error?.localizedDescription, "some other error")
        XCTAssertEqual(unsentComments.count, 1)

        // WHEN the server has it
        api.mock(getSubmission, value: .make(submission_comments: [.make(id: "42", attachments: [.make(id: "7")])]))
        upload.fetch(upload.callback)
        // THEN
        XCTAssertEqual(comment?.id, "42")
        XCTAssertEqual(unsentComments, [])
        XCTAssertEqual(isSent, false)
    }

    func test_fetch_whenServerLeavesOutAFile_shouldKeepItAndSendOnlyThatOneAgain() throws {
        let files = try ["name 1", "name 2"].map(addFile)
        let answer = APISubmission.make(submission_comments: [.make(id: "42", attachments: [.make(id: "name 1")])])
        api.mock(makeRequest(fileIDs: ["name 1", "name 2"]), value: answer)
        api.mock(makeRequest(fileIDs: ["name 2", "name 1"]), value: answer)

        // WHEN
        fetchAndUpload(files)
        // THEN
        XCTAssertEqual(comment?.id, "42")
        XCTAssertEqual(unsentComments, [UnsentComment(batchID: "5", attempt: nil, missingFileNames: ["name 2.txt"])])
        XCTAssertEqual(unsentComments.first?.text, "One file was not included: name 2.txt.")
        XCTAssertEqual(unsentComments.first?.buttonTitle, "Send the file again")
        let left = try XCTUnwrap((UploadManager.shared.viewContext.fetch() as [File]).first { $0.batchID == "5" })
        XCTAssertEqual(left.id, nil)
        XCTAssertEqual(left.localFileURL.map { FileManager.default.fileExists(atPath: $0.path) }, true)

        // WHEN the person sends it again
        api.mock(
            makeRequest(fileIDs: ["name 2"], text: "[Attached file]"),
            value: .make(submission_comments: [.make(id: "43", attachments: [.make(id: "name 2")])])
        )
        fetchAndUpload([left])
        // THEN
        XCTAssertEqual(comment?.id, "43")
        XCTAssertEqual(unsentComments, [])
        XCTAssertEqual((UploadManager.shared.viewContext.fetch() as [File]).filter { $0.batchID == "5" }, [])
    }

    func test_fetch_whenServerLeavesOutTheOnlyFile_shouldKeepIt() throws {
        let file = try addFile(name: "name 1")
        api.mock(makeRequest(fileIDs: ["name 1"]), value: .make(submission_comments: [.make(id: "42", attachments: nil)]))

        fetchAndUpload([file])

        XCTAssertEqual(comment?.id, "42")
        XCTAssertEqual(unsentComments.map(\.missingFileNames), [["name 1.txt"]])
        XCTAssertEqual(file.localFileURL.map { FileManager.default.fileExists(atPath: $0.path) }, true)
    }

    func test_fetch_whenLastCommentIsOfAnotherPerson_shouldFindTheOwnOne() throws {
        let file = try addFile(name: "name 1")
        let url = try XCTUnwrap(file.localFileURL)
        api.mock(makeRequest(fileIDs: ["name 1"]), value: .make(submission_comments: [
            .make(id: "42", attachments: [.make(id: "name 1")]),
            .make(id: "43", attachments: nil)
        ]))

        fetchAndUpload([file])

        XCTAssertEqual(comment?.id, "42")
        XCTAssertEqual(unsentComments, [])
        XCTAssertEqual(FileManager.default.fileExists(atPath: url.path), false)
    }

    func test_askToRemove_shouldDeleteTheFilesOnlyAfterTheAnswer() throws {
        let file = try addFile(name: "name 1")
        file.uploadError = MissingFiles(arrived: 1, sent: 2, name: "name 1.txt").uploadError
        try UploadManager.shared.viewContext.save()
        let url = try XCTUnwrap(file.localFileURL)

        try XCTUnwrap(unsentComments.first).askToRemove(env: environment, from: UIViewController())
        XCTAssertEqual(unsentComments.count, 1)
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        let action = try XCTUnwrap(alert.actions.last as? AlertAction)
        action.handler?(action)

        XCTAssertEqual(unsentComments, [])
        XCTAssertEqual(FileManager.default.fileExists(atPath: url.path), false)
    }

    func test_text_whenSeveralFilesAreMissing() {
        let testee = UnsentComment(batchID: "5", attempt: nil, missingFileNames: ["name 1.txt", "name 2.txt"])

        XCTAssertEqual(testee.text, "2 files were not included: name 1.txt, name 2.txt.")
        XCTAssertEqual(testee.buttonTitle, "Send the files again")
    }

    func test_text_whenNothingOfACommentWithSeveralFilesArrived_shouldCountTheFiles() throws {
        let files = try ["name 1", "name 2"].map(addFile)
        XCTAssertEqual(environment.uploadManager.unsentComment(batchID: "5", courseID: "1", assignmentID: "2", userID: "3"), nil)

        environment.uploadManager.markCommentAsUnsent(batchID: "5", error: nil)

        let testee = environment.uploadManager.unsentComment(batchID: "5", courseID: "1", assignmentID: "2", userID: "3")
        XCTAssertEqual(testee?.fileCount, files.count)
        XCTAssertEqual(testee?.text, "A comment with 2 files was not sent.")
        XCTAssertEqual(testee?.buttonTitle, "Retry")
        XCTAssertEqual(UnsentComment(batchID: "5", attempt: nil).text, "A comment with a file was not sent.")
    }

    func test_text_whenFileIsTooLarge_shouldSaySoAndOfferNoNewTry() throws {
        _ = try addFile(name: "name 1")

        environment.uploadManager.markCommentAsUnsent(batchID: "5", error: NSError.instructureError(KeptReason.tooLarge.text))

        XCTAssertEqual(unsentComments.first?.text, "A comment with a file was not sent. The file is too large.")
        XCTAssertEqual(unsentComments.first?.canBeSentAgain, false)
    }

    private func addFile(name: String) throws -> File {
        UUID.reset()
        let url = workingDirectory.appendingPathComponent("\(name).txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        let file = try environment.uploadManager.add(url: url, batchID: "5")
        file.context = upload.uploadContext
        try UploadManager.shared.viewContext.save()
        return file
    }

    /// The upload is a mock, so this gives the files the numbers of the server.
    private func fetchAndUpload(_ files: [File]) {
        comment = nil
        let names = files.map { ($0.filename as NSString).deletingPathExtension }
        UploadFileComment(env: environment, courseID: "1", assignmentID: "2", userID: "3", isGroup: false, batchID: "5", attempt: nil)
            .fetch { [weak self] comment, _ in self?.comment = comment }
        for (file, name) in zip(files, names) { file.id = name }
        try? UploadManager.shared.viewContext.save()
        waitUntil(5, shouldFail: true) { comment != nil }
    }

    private func makeRequest(fileIDs: [String], text: String = "") -> PutSubmissionGradeRequest {
        PutSubmissionGradeRequest(
            courseID: "1",
            assignmentID: "2",
            userID: "3",
            body: .init(comment: .init(fileIDs: fileIDs, text: text, forGroup: false, attempt: nil), submission: nil)
        )
    }

    private var getSubmission: GetSubmissionRequest {
        GetSubmissionRequest(context: .course("1"), assignmentID: "2", userID: "3")
    }

    func testSuccessWithAttemptField() throws {
        lazy var upload = UploadFileComment(env: environment, courseID: "1", assignmentID: "2", userID: "3", isGroup: false, batchID: "5", attempt: 19)
        let context = UploadManager.shared.viewContext
        let file = File.make(batchID: "5", removeID: true, session: currentSession, in: context)
        api.mock(PutSubmissionGradeRequest(
            courseID: upload.courseID,
            assignmentID: upload.assignmentID,
            userID: upload.userID,
            body: .init(comment: .init(fileIDs: ["1"], forGroup: upload.isGroup, attempt: 19), submission: nil)
        ), value: APISubmission.make(
            submission_comments: [ APISubmissionComment.make(attempt: 19) ]
        ))
        let called = self.expectation(description: "success callback was called")
        upload.fetch { comment, error in
            XCTAssertNotNil(comment)
            XCTAssertNil(error)
            XCTAssertEqual(comment?.attemptFromAPI, 19)
            called.fulfill()
        }
        file.id = "1"
        try context.save()
        wait(for: [called], timeout: 1)
    }
}
