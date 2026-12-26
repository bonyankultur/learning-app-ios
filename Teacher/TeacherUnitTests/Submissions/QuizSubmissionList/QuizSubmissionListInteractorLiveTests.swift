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
import CoreData
import TestsFoundation
import XCTest
@testable import Core
@testable import Teacher

class QuizSubmissionListInteractorLiveTests: TeacherTestCase {
    private var subscriptions = Set<AnyCancellable>()
    private var testee: QuizSubmissionListInteractorLive!
    private let courseID = "1"
    private let quizID = "2"

    override func setUp() {
        super.setUp()

        let quizSubmissionUsersRequest = GetQuizSubmissionUsers(courseID: courseID)
        api.mock(quizSubmissionUsersRequest, value: [
            .make(id: ID("1"), name: "First"),
            .make(id: ID("2"), name: "Second")
        ])

        let quizSubmissionsRequest = GetAllQuizSubmissions(courseID: courseID, quizID: quizID)
        let quizSubmissions: [APIQuizSubmission] = [
            .make(id: "1", quiz_id: ID(quizID), user_id: "1", workflow_state: .complete)
        ]
        api.mock(quizSubmissionsRequest, value: GetAllQuizSubmissionsRequest.Response(quiz_submissions: quizSubmissions, submissions: nil))

        let getQuizRequest = GetQuizRequest(courseID: courseID, quizID: quizID)
        api.mock(getQuizRequest, value: .make(id: ID(quizID), title: "test quiz"))

        let getCourseRequest = GetCourse(courseID: courseID)
        api.mock(getCourseRequest, value: .make(id: "1", name: "test course"))

        testee = QuizSubmissionListInteractorLive(env: environment, courseID: courseID, quizID: quizID)

        waitForState(.data)
    }

    override func tearDown() {
        subscriptions.removeAll()
        super.tearDown()
    }

    func testPopulatesListItems() {
        XCTAssertEqual(testee.state.value, .data)
        XCTAssertEqual(testee.submissions.value.map { $0.name }, ["First", "Second"])
        XCTAssertEqual(testee.quizTitle.value, "test quiz")
    }

    func testFilter() {
        XCTAssertEqual(testee.submissions.value.count, 2)

        testee
            .setFilter(.submitted)
            .sink()
            .store(in: &subscriptions)

        XCTAssertEqual(testee.state.value, .data)
        XCTAssertEqual(testee.submissions.value.count, 1)
    }

    func testRefresh() {
        let quizSubmissionUsersRequest = GetQuizSubmissionUsers(courseID: courseID)
        api.mock(quizSubmissionUsersRequest, value: nil, response: nil, error: NSError.instructureError("Failed"))
        var isNotUpdated = false
        testee.isNotUpdated.sink { isNotUpdated = $0 }.store(in: &subscriptions)
        performRefresh()
        // The saved students stay, with a quiet line.
        waitUntil(5, shouldFail: true) { isNotUpdated }
        XCTAssertEqual(testee.state.value, .data)
        XCTAssertEqual(testee.submissions.value.map { $0.name }, ["First", "Second"])

        api.mock(quizSubmissionUsersRequest, value: [.make(id: ID("5"), name: "Fifth")])
        performRefresh()
        waitUntil(5, shouldFail: true) { testee.submissions.value.map { $0.name } == ["Fifth"] }
        waitUntil(5, shouldFail: true) { !isNotUpdated }
        XCTAssertEqual(testee.state.value, .data)
    }

    // MARK: - What the page knows about the answers

    func test_state_whenNobodyHasAnsweredAndTheUpdateFails_shouldKeepTheStudents() {
        let submissions = GetAllQuizSubmissions(courseID: courseID, quizID: quizID)
        api.mock(submissions, value: .init(quiz_submissions: [], submissions: nil))
        performRefresh()
        // The database of the tests writes where the page reads, so the page hears that all students are deleted before they come back. The
        // app writes in the background, see `GetQuizSubmissionUsersTests`. So this waits for the students, and without a network nobody
        // writes them again.
        drainMainQueue()
        waitUntil(5, shouldFail: true) { testee.state.value == .data }
        var states: [StoreState] = []
        testee.state.sink { states.append($0) }.store(in: &subscriptions)
        var isNotUpdated = false
        testee.isNotUpdated.sink { isNotUpdated = $0 }.store(in: &subscriptions)

        // WHEN there is no network
        api.mock(submissions, error: URLError(.timedOut))
        api.mock(GetQuizSubmissionUsers(courseID: courseID), error: URLError(.timedOut))
        api.mock(GetQuizRequest(courseID: courseID, quizID: quizID), error: URLError(.timedOut))
        performRefresh()
        waitUntil(5, shouldFail: true) { isNotUpdated }
        performRefresh()
        drainMainQueue()
        // THEN
        XCTAssertEqual(Set(states), [.data])
        XCTAssertEqual(testee.submissions.value.map(\.name), ["First", "Second"])
        XCTAssertEqual(isNotUpdated, true)

        // WHEN only the question for the answers fails
        api.mock(GetQuizSubmissionUsers(courseID: courseID), value: [.make(id: ID("5"), name: "Fifth")])
        api.mock(GetQuizRequest(courseID: courseID, quizID: quizID), value: .make(id: ID(quizID), title: "test quiz"))
        performRefresh()
        // THEN
        waitUntil(5, shouldFail: true) { testee.submissions.value.map(\.name) == ["Fifth"] && testee.state.value == .data }
        XCTAssertEqual(isNotUpdated, true)

        // WHEN the server answers again
        api.mock(submissions, value: .init(quiz_submissions: [], submissions: nil))
        performRefresh()
        // THEN
        waitUntil(5, shouldFail: true) { !isNotUpdated && testee.state.value == .data }
    }

    func test_state_whenTheServerHasNeverSaidWhoHasAnswered_shouldBeError() {
        let otherQuizID = "7"
        api.mock(GetQuizRequest(courseID: courseID, quizID: otherQuizID), value: .make(id: ID(otherQuizID)))
        api.mock(GetAllQuizSubmissions(courseID: courseID, quizID: otherQuizID), error: URLError(.timedOut))
        // Another page has saved a single one.
        QuizSubmission.save(.make(id: "42", quiz_id: ID(otherQuizID), user_id: "1", workflow_state: .complete), in: databaseClient)
        try? databaseClient.save()

        testee = QuizSubmissionListInteractorLive(env: environment, courseID: courseID, quizID: otherQuizID)

        waitForState(.error)
        XCTAssertNotNil(testee.error)
    }

    func testCreateMessageUserInfo() {
        let expectedRecipients = [
            ["id": "1", "name": "First", "avatar_url": nil],
            ["id": "2", "name": "Second", "avatar_url": nil]
        ]

        let expectation = expectation(description: "Expected state reached")
        var result: [String: Any] = [:]
        testee
            .createMessageUserInfo()
            .sink {
                result = $0
                expectation.fulfill()
            }
            .store(in: &subscriptions)
        wait(for: [expectation], timeout: 1)

        XCTAssertFalse(result.isEmpty)
        XCTAssertEqual(result["recipients"] as? [[String: String?]], expectedRecipients)
        XCTAssertEqual(result["subject"] as? String, "test quiz")
        XCTAssertEqual(result["contextName"] as? String, "test course")
        XCTAssertEqual(result["contextCode"] as? String, "course_1")
    }

    private func performRefresh() {
        let refreshed = expectation(description: "Expected state reached")
        testee
            .refresh()
            .sink { refreshed.fulfill() }
            .store(in: &subscriptions)
        wait(for: [refreshed], timeout: 1)
    }

    private func waitForState(_ state: StoreState) {
        let stateUpdate = expectation(description: "Expected state reached")
        stateUpdate.assertForOverFulfill = false
        let subscription = testee
            .state
            .sink {
                if $0 == state {
                    stateUpdate.fulfill()
                }
            }
        wait(for: [stateUpdate], timeout: 1)
        subscription.cancel()
    }
}
