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

import CoreData
import Foundation
import TestsFoundation
import XCTest
@testable import Core

class GetQuizSubmissionUsersTest: CoreTestCase {
    let courseID = "1"

    func testProperties() {
        let useCase = GetQuizSubmissionUsers(courseID: courseID)
        XCTAssertEqual(useCase.cacheKey, "quizsubmission-users-1")
        XCTAssertEqual(useCase.request.context.id, courseID)
        XCTAssertEqual(useCase.request.enrollment_type, .student)
        XCTAssertNil(useCase.request.search_term)

        XCTAssertEqual(useCase.scope, Scope.where(#keyPath(QuizSubmissionUser.courseID), equals: courseID, orderBy: #keyPath(QuizSubmissionUser.name)))
    }

    func testWriteNothing() {
        GetQuizSubmissionUsers(courseID: courseID).write(response: nil, urlResponse: nil, to: databaseClient)
        let users: [QuizSubmissionUser] = databaseClient.fetch()
        XCTAssertEqual(users.count, 0)
    }

    func testWrite() {
        let useCase = GetQuizSubmissionUsers(courseID: courseID)
        let response = [APIUser.make(id: "1"), APIUser.make(id: "2")]

        useCase.write(response: response, urlResponse: nil, to: databaseClient)
        XCTAssertNoThrow(try databaseClient.save())

        let users: [QuizSubmissionUser] = databaseClient.fetch(scope: useCase.scope)
        XCTAssertEqual(users.count, 2)
    }

    /// With the database of the app and not the one of the tests. That one writes where the page reads, so a page hears each step. The app
    /// writes in the background, and a page must hear the old students and the new ones, and nothing between them.
    func test_refresh_withTheDatabaseOfTheApp_shouldNeverGiveAnEmptyList() {
        let container = NSPersistentContainer.create(appGroup: nil, session: .make(userID: "some user"))
        addTeardownBlock { container.destroy() }
        environment.database = container
        let useCase = GetQuizSubmissionUsers(courseID: courseID)
        let store = environment.subscribe(useCase)
        var lists: [[String]] = []
        let subscription = store.allObjects.sink { lists.append($0.map(\.id)) }
        api.mock(useCase, value: [.make(id: "7", name: "name 1"), .make(id: "8", name: "name 2")])
        store.refresh(force: true)
        waitUntil(5, shouldFail: true) { lists.last == ["7", "8"] }

        // WHEN all of them are deleted and written again
        lists = []
        api.mock(useCase, value: [.make(id: "8", name: "name 2"), .make(id: "9", name: "name 3")])
        store.refresh(force: true)
        // THEN
        waitUntil(5, shouldFail: true) { lists.last == ["8", "9"] }
        XCTAssertEqual(lists.contains([]), false)
        subscription.cancel()
    }
}
