//
// This file is part of a modified copy of Canvas.
// Copyright (C) 2026-present  The contributors of this copy.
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

@testable import Core
import Combine
import XCTest

final class StudentTeachersInteractorTests: CoreTestCase {

    private static let testData = (
        courseID: "7",
        studentID: "42",
        groupID: "100",
        otherGroupID: "101",
        studentName: "some student"
    )
    private lazy var testData = Self.testData

    private var testee: StudentTeachersInteractor!
    private var subscriptions: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        testee = .init(env: environment)
        subscriptions = []
        mockEnrollment(userID: testData.studentID, type: "StudentEnrollment", groupID: testData.groupID, name: testData.studentName)
        mockTeachers(ids: ["1", "2"])
    }

    override func tearDown() {
        testee = nil
        subscriptions = nil
        super.tearDown()
    }

    func test_teachers_whenGroupHasTeacher_shouldBeOnlyThisTeacher() {
        mockEnrollment(userID: "1", type: "TeacherEnrollment", groupID: testData.otherGroupID)
        mockEnrollment(userID: "2", type: "TeacherEnrollment", groupID: testData.groupID)

        let result = load()

        XCTAssertEqual(result?.teachers.map(\.ids), [["2"]])
        XCTAssertEqual(result?.studentName, testData.studentName)
    }

    func test_teachers_whenGroupHasTwoTeachers_shouldBeBothInOrder() {
        mockEnrollment(userID: "1", type: "TeacherEnrollment", groupID: testData.groupID)
        mockEnrollment(userID: "2", type: "TeacherEnrollment", groupID: testData.groupID)

        XCTAssertEqual(load()?.teachers.map(\.ids), [["1"], ["2"]])
    }

    func test_teachers_whenGroupHasNoTeacher_shouldBeAllTeachersOfCourse() {
        mockEnrollment(userID: "1", type: "TeacherEnrollment", groupID: testData.otherGroupID)
        mockEnrollment(userID: "2", type: "TeacherEnrollment", groupID: testData.otherGroupID)

        XCTAssertEqual(load()?.teachers.map(\.ids), [["1"], ["2"]])
    }

    func test_teachers_whenCourseHasOneTeacher_shouldNotNeedTheGroup() {
        mockTeachers(ids: ["1"])

        XCTAssertEqual(load()?.teachers.map(\.ids), [["1"]])
    }

    func test_teachers_whenOneRequestFails_shouldFail() {
        mockEnrollment(userID: "1", type: "TeacherEnrollment", groupID: testData.groupID)
        api.mock(enrollmentRequest(userID: "2"), error: NSError.instructureError("some error"))

        XCTAssertEqual(load(), nil)
    }

    // MARK: - Private helpers

    /// Nil after a failure.
    private func load() -> StudentTeachersInteractor.Result? {
        var result: StudentTeachersInteractor.Result?
        testee.teachers(ofStudent: testData.studentID, inCourse: testData.courseID)
            .sink(receiveCompletion: { _ in }, receiveValue: { result = $0 })
            .store(in: &subscriptions)
        drainMainQueue()
        return result
    }

    private func mockTeachers(ids: [String]) {
        api.mock(
            GetSearchRecipientsRequest(context: .course(testData.courseID), qualifier: .teachers),
            value: ids.map { .make(id: ID($0), name: "teacher \($0)") }
        )
    }

    private func enrollmentRequest(userID: String) -> GetEnrollmentsRequest {
        GetEnrollmentsRequest(context: .course(testData.courseID), userID: userID)
    }

    private func mockEnrollment(userID: String, type: String, groupID: String, name: String = "some name") {
        api.mock(enrollmentRequest(userID: userID), value: [
            .make(
                id: userID,
                course_id: testData.courseID,
                course_section_id: groupID,
                type: type,
                user_id: userID,
                user: .make(id: ID(userID), name: name)
            )
        ])
    }
}
