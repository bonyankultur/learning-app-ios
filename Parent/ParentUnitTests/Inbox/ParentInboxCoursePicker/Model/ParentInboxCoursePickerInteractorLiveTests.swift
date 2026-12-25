//
// This file is part of Canvas.
// Copyright (C) 2025-present  Instructure, Inc.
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
@testable import Parent
import TestsFoundation
import XCTest

class ParentInboxCoursePickerInteractorLiveTests: ParentTestCase {
    private var testee: ParentInboxCoursePickerInteractorLive!
    private var observerId: String!

    override func setUp() {
        super.setUp()
        observerId = env.currentSession?.userID ?? ""
        mockData()

        testee = ParentInboxCoursePickerInteractorLive(env: env)

        waitForState(.data)
    }

    func testPopulatesListItems() {
        XCTAssertEqual(testee.state.value, .data)
        XCTAssertEqual(testee.studentContextItems.value.count, 2)
        XCTAssertEqual(testee.studentContextItems.value[0].course.name, "Course 1")
        XCTAssertEqual(testee.studentContextItems.value[0].studentDisplayName, "Student 1")
        XCTAssertEqual(testee.studentContextItems.value[1].course.name, "Course 2")
        XCTAssertEqual(testee.studentContextItems.value[1].studentDisplayName, "Student 2")
    }

    func test_items_shouldHaveTheOrderOfTheFirstPage() {
        api.mock(GetCourses(), value: [
            .make(id: "10", name: "name a", course_code: "code a"),
            .make(id: "11", name: "name b", course_code: "code 1/b"),
            .make(id: "12", name: "name c", course_code: "code 1/c"),
            .make(id: "13", name: "name d", course_code: "code 1"),
            .make(id: "20", name: "name e", course_code: "code 2")
        ])
        api.mock(GetObservedEnrollments(observerID: observerId), value: [
            makeEnrollment(id: "1", courseID: "10", studentID: "8"),
            makeEnrollment(id: "2", courseID: "11", studentID: "8"),
            makeEnrollment(id: "3", courseID: "20", studentID: "7"),
            makeEnrollment(id: "4", courseID: "12", studentID: "8"),
            makeEnrollment(id: "5", courseID: "13", studentID: "8")
        ])
        // The places that the school gave
        GetDashboardCards().write(
            response: ["20", "13", "12", "11", "10"].map { APIDashboardCard.make(id: ID($0)) },
            urlResponse: nil,
            to: databaseClient
        )

        testee.refresh()
        waitUntil(5) { testee.studentContextItems.value.count == 5 }

        XCTAssertEqual(testee.studentContextItems.value.map(\.studentId), ["7", "8", "8", "8", "8"])
        XCTAssertEqual(testee.studentContextItems.value.map(\.course.id), ["20", "13", "12", "11", "10"])
    }

    // MARK: - Private helpers

    private func makeEnrollment(id: String, courseID: String, studentID: String) -> APIEnrollment {
        .make(
            id: id,
            course_id: courseID,
            user_id: observerId,
            observed_user: APIUser.make(id: ID(studentID), name: "student \(studentID)")
        )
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
        let coursesExpectation = XCTestExpectation(description: "Request was sent")

        let enrollment1 = APIEnrollment.make(
            id: "1",
            course_id: "1",
            user_id: observerId,
            observed_user: APIUser.make(id: "1", name: "Student 1")
        )
        let enrollment2 = APIEnrollment.make(
            id: "2",
            course_id: "2",
            user_id: observerId,
            observed_user: APIUser.make(id: "2", name: "Student 2")
        )
        let enrollment3 = APIEnrollment.make(
            id: "3",
            course_id: "2",
            user_id: observerId
        )
        let enrollments = [enrollment1, enrollment2, enrollment3]
        let enrollmentsExpectation = XCTestExpectation(description: "Request was sent")

        api.mock(GetCourses(), expectation: coursesExpectation, value: courses)
        api.mock(GetObservedEnrollments(observerID: observerId), expectation: enrollmentsExpectation, value: enrollments)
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
        wait(for: [stateUpdate], timeout: 5)
        subscription.cancel()
    }
}
