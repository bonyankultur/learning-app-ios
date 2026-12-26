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

class CreateTextCommentTests: CoreTestCase {
    lazy var create = CreateTextComment(
        env: environment,
        courseID: "1",
        assignmentID: "2",
        userID: "3",
        isGroup: false,
        text: "comment",
        attempt: nil
    )
    var comment: SubmissionComment?
    var error: Error?

    override func setUp() {
        super.setUp()
        create.callback = { [weak self] (comment, error) in
            self?.comment = comment
            self?.error = error
        }
    }

    func testCancel() {
        XCTAssertNoThrow(create.cancel())
    }

    func testFetch() {
        create.fetch(create.callback)
        XCTAssert(create.env === environment)
    }

    func test_fetch_whenNightlyDownloadIsRunning_shouldNotSendItForTheOtherAccount() {
        environment.userDidLogin(session: currentSession)
        environment.userDidLogin(session: .make(userID: "some other id"), isSilent: true)

        create.fetch(create.callback)

        XCTAssertEqual(error?.localizedDescription, "This is not possible right now. Try again in a while.")
        XCTAssertNil(create.placeholderID)
        XCTAssertNil(create.task)
    }

    func testSavePlaceholderError() {
        environment.currentSession = nil
        create.savePlaceholder()
        XCTAssertNotNil(error)
    }

    func testPutCommentError() {
        api.mock(PutSubmissionGradeRequest(
            courseID: create.courseID,
            assignmentID: create.assignmentID,
            userID: create.userID,
            body: .init(comment: .init(text: "comment", forGroup: create.isGroup, attempt: nil), submission: nil)
        ), error: NSError.internalError())
        create.putComment()
        XCTAssertNotNil(error)
    }

    func test_fetch_whenServerRefusesIt_shouldNotLeaveACommentThatLooksSent() {
        api.mock(PutSubmissionGradeRequest(
            courseID: create.courseID,
            assignmentID: create.assignmentID,
            userID: create.userID,
            body: .init(comment: .init(text: "comment", forGroup: create.isGroup, attempt: nil), submission: nil)
        ), error: NSError.internalError())

        create.fetch(create.callback)

        waitUntil(5, shouldFail: true) { error != nil }
        waitUntil(5, shouldFail: true) { (databaseClient.fetch() as [SubmissionComment]).isEmpty }
    }

    func testPlaceholderCreated() {
        let called = expectation(description: "called")
        create.fetch { [weak self] comment, error in
            self?.comment = comment
            self?.error = error
            called.fulfill()
        }
        wait(for: [called], timeout: 5)
        XCTAssertNil(comment)
        XCTAssertNil(error)

        let comments: [SubmissionComment] = databaseClient.fetch()
        XCTAssertEqual(comments.first?.id.hasPrefix("placeholder-"), true)
        XCTAssertEqual(comments.first?.comment, create.text)
    }

    func testSuccess() {
        api.mock(PutSubmissionGradeRequest(
            courseID: create.courseID,
            assignmentID: create.assignmentID,
            userID: create.userID,
            body: .init(comment: .init(text: "comment", forGroup: create.isGroup, attempt: nil), submission: nil)
        ), value: APISubmission.make(
            submission_comments: [ .make() ]
        ))
        let called = expectation(description: "called")
        create.fetch { [weak self] comment, error in
            self?.comment = comment
            self?.error = error
            called.fulfill()
        }
        wait(for: [called], timeout: 5)
        XCTAssertNotNil(comment)
        XCTAssertNil(error)
    }

    func test_fetch_whenLastCommentIsOfAnotherPerson_shouldFindTheOwnOne() {
        let writerID = ID(currentSession.userID)
        // The same words were there before.
        SubmissionComment.make(from: .make(id: "7", author_id: writerID))
        api.mock(PutSubmissionGradeRequest(
            courseID: create.courseID,
            assignmentID: create.assignmentID,
            userID: create.userID,
            body: .init(comment: .init(text: "comment", forGroup: create.isGroup, attempt: nil), submission: nil)
        ), value: APISubmission.make(
            submission_comments: [
                .make(id: "7", author_id: writerID),
                .make(id: "8", author_id: writerID),
                .make(id: "9", author_id: "some other id", comment: "some other text")
            ]
        ))
        let called = expectation(description: "called")
        var id: String?

        create.fetch { comment, _ in
            id = comment?.id
            called.fulfill()
        }

        wait(for: [called], timeout: 5)
        XCTAssertEqual(id, "8")
    }

    func test_fetch_whenServerChangesTheWords_shouldNotTakeTheCommentOfAnotherPerson() {
        api.mock(PutSubmissionGradeRequest(
            courseID: create.courseID,
            assignmentID: create.assignmentID,
            userID: create.userID,
            body: .init(comment: .init(text: "comment", forGroup: create.isGroup, attempt: nil), submission: nil)
        ), value: APISubmission.make(
            submission_comments: [
                .make(id: "8", author_id: ID(currentSession.userID), comment: "some changed text"),
                .make(id: "9", author_id: "some other id", comment: "some other text")
            ]
        ))
        let called = expectation(description: "called")

        create.fetch { [weak self] comment, _ in
            self?.comment = comment
            called.fulfill()
        }

        wait(for: [called], timeout: 5)
        XCTAssertEqual(comment?.id, "8")
    }

    func testSuccessWithAttemptField() {
        lazy var create = CreateTextComment(
            env: environment,
            courseID: "1",
            assignmentID: "2",
            userID: "3",
            isGroup: false,
            text: "comment",
            attempt: 19
        )
        api.mock(PutSubmissionGradeRequest(
            courseID: create.courseID,
            assignmentID: create.assignmentID,
            userID: create.userID,
            body: .init(comment: .init(text: "comment", forGroup: create.isGroup, attempt: 19), submission: nil)
        ), value: APISubmission.make(
            submission_comments: [ .make(attempt: 19) ]
        ))
        let called = expectation(description: "called")
        create.fetch { [weak self] comment, error in
            self?.comment = comment
            self?.error = error
            called.fulfill()
        }
        wait(for: [called], timeout: 5)
        XCTAssertNotNil(comment)
        XCTAssertEqual(comment?.attemptFromAPI, 19)
        XCTAssertNil(error)
    }

    func test_fetch_whenPersonChangesBeforeTheAnswer_shouldSaveItForTheWriter() {
        let answer = api.mock(PutSubmissionGradeRequest(
            courseID: create.courseID,
            assignmentID: create.assignmentID,
            userID: create.userID,
            body: .init(comment: .init(text: "comment", forGroup: create.isGroup, attempt: nil), submission: nil)
        ), value: APISubmission.make(submission_comments: [ .make() ]))
        answer.suspend()
        let databaseOfNextPerson = resetSingleSharedTestDatabase()

        // WHEN
        create.fetch(create.callback)
        environment.database = databaseOfNextPerson
        answer.resume()
        // THEN
        XCTAssertNotNil(comment)
        let comments: [SubmissionComment] = databaseClient.fetch()
        XCTAssertEqual(comments.map { $0.id.hasPrefix("placeholder-") }, [false])
        XCTAssertEqual(databaseOfNextPerson.viewContext.fetch() as [SubmissionComment], [])
    }
}
