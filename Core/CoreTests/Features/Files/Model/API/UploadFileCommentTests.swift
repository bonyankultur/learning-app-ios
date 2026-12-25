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
