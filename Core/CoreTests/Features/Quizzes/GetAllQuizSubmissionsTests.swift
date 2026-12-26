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
import XCTest
@testable import Core

class GetAllQuizSubmissionsTest: CoreTestCase {
    let courseID = "1"
    let quizID = "2"

    func testProperties() {
        let useCase = GetAllQuizSubmissions(courseID: courseID, quizID: quizID)
        XCTAssertEqual(useCase.cacheKey, "get-courses-1-quizzes-2-submissions")
        XCTAssertEqual(useCase.request.courseID, courseID)
        XCTAssertEqual(useCase.request.quizID, quizID)
        XCTAssertEqual(useCase.scope, Scope.where(#keyPath(QuizSubmission.quizID), equals: quizID, orderBy: #keyPath(QuizSubmission.userID), ascending: false))
    }

    func test_fetch_whenThereAreSeveralPages_shouldSaveAllOrNothing() throws {
        let useCase = GetAllQuizSubmissions(courseID: courseID, quizID: quizID)
        let nextURL = try XCTUnwrap(URL(string: "https://canvas.instructure.com/api/v1/next"))
        let firstAnswer = try XCTUnwrap(HTTPURLResponse(
            url: .make(),
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Link": "<\(nextURL.absoluteString)>; rel=\"next\""]
        ))
        let submission = { [quizID] (id: String) in
            APIQuizSubmission.make(id: ID(id), quiz_id: ID(quizID), user_id: ID(id), workflow_state: .complete)
        }
        api.mock(useCase, value: .init(quiz_submissions: [submission("7")], submissions: nil), response: firstAnswer)
        let nextRequest = try XCTUnwrap(useCase.getNext(from: firstAnswer))

        // WHEN the second page fails
        api.mock(nextRequest, error: URLError(.timedOut))
        var isAnswered = false
        useCase.fetch(environment: environment, force: true) { _, _, _ in isAnswered = true }
        waitUntil(5, shouldFail: true) { isAnswered }
        // THEN
        XCTAssertEqual((databaseClient.fetch(scope: useCase.scope) as [QuizSubmission]).count, 0)
        XCTAssertEqual(useCase.lastAnswer(in: databaseClient), nil)

        // WHEN both come
        api.mock(nextRequest, value: .init(quiz_submissions: [submission("42")], submissions: nil))
        useCase.fetch(environment: environment, force: true)
        // THEN
        waitUntil(5, shouldFail: true) { (databaseClient.fetch(scope: useCase.scope) as [QuizSubmission]).count == 2 }
        XCTAssertNotNil(useCase.lastAnswer(in: databaseClient))
    }

    func testWriteNothing() {
        GetAllQuizSubmissions(courseID: courseID, quizID: quizID).write(response: nil, urlResponse: nil, to: databaseClient)
        let submissions: [QuizSubmission] = databaseClient.fetch()
        XCTAssertEqual(submissions.count, 0)
    }

    func testWrite() {
        let id = ID(stringLiteral: quizID)
        Quiz.make(from: APIQuiz.make(id: id), courseID: courseID)
        let useCase = GetAllQuizSubmissions(courseID: courseID, quizID: quizID)
        let quizSubmissions: [APIQuizSubmission] = [
            .make(id: "1", quiz_id: ID(quizID), user_id: "1", workflow_state: .complete),
            .make(id: "2", quiz_id: ID(quizID), user_id: "2", workflow_state: .pending_review)
        ]
        useCase.write(response: .init(quiz_submissions: quizSubmissions, submissions: nil), urlResponse: nil, to: databaseClient)
        XCTAssertNoThrow(try databaseClient.save())
        let submissions: [QuizSubmission] = databaseClient.fetch(scope: useCase.scope)
        XCTAssertEqual(submissions.count, 2)
    }
}
