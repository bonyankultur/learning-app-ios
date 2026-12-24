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
import XCTest

final class ParentHomeroomCardViewModelTests: CoreTestCase {

    private static let testData = (
        courseID: "7",
        studentID: "42",
        groupID: "100",
        otherGroupID: "101",
        studentName: "some student",
        teacherName1: "teacher 1",
        teacherName2: "teacher 2"
    )
    private lazy var testData = Self.testData

    private var testee: ParentHomeroomCardViewModel!

    override func setUp() {
        super.setUp()
        api.mock(
            GetAllAnnouncementsRequest(contextCodes: ["course_\(testData.courseID)"], activeOnly: true, latestOnly: true),
            value: [.make(id: "5", title: "some title")]
        )
        mockEnrollment(userID: testData.studentID, type: "StudentEnrollment", groupID: testData.groupID, name: testData.studentName)
        api.mock(teachersRequest, value: [
            .make(id: "1", name: testData.teacherName1),
            .make(id: "2", name: testData.teacherName2)
        ])
        let course = Course.save(
            .make(id: ID(testData.courseID), name: "some name", syllabus_body: "some body", public_description: "some time"),
            in: databaseClient
        )
        testee = .init(course: course, studentID: testData.studentID, env: environment)
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    // MARK: - Known at once

    func test_basicProperties_beforeLoading() {
        XCTAssertEqual(testee.name, "some name")
        XCTAssertEqual(testee.timeAndAges, "some time")
        XCTAssertEqual(testee.hasImportantInfo, true)
        XCTAssertEqual(testee.message, nil)
        XCTAssertEqual(testee.teachers, [])
    }

    // MARK: - Teachers

    func test_teachers_whenGroupHasTeacher_shouldBeOnlyThisTeacher() {
        mockEnrollment(userID: "1", type: "TeacherEnrollment", groupID: testData.otherGroupID)
        mockEnrollment(userID: "2", type: "TeacherEnrollment", groupID: testData.groupID)

        load()

        XCTAssertEqual(testee.teachers.map(\.name), [testData.teacherName2])
        XCTAssertEqual(testee.recipients.map(\.ids), [["2"]])
        XCTAssertEqual(testee.studentName, testData.studentName)
    }

    func test_teachers_whenGroupHasTwoTeachers_shouldBeBothInOrder() {
        mockEnrollment(userID: "1", type: "TeacherEnrollment", groupID: testData.groupID)
        mockEnrollment(userID: "2", type: "TeacherEnrollment", groupID: testData.groupID)

        load()

        XCTAssertEqual(testee.recipients.map(\.ids), [["1"], ["2"]])
    }

    func test_teachers_whenGroupHasNoTeacher_shouldBeAllTeachersOfClass() {
        mockEnrollment(userID: "1", type: "TeacherEnrollment", groupID: testData.otherGroupID)
        mockEnrollment(userID: "2", type: "TeacherEnrollment", groupID: testData.otherGroupID)

        load()

        XCTAssertEqual(testee.recipients.map(\.ids), [["1"], ["2"]])
    }

    func test_teachers_whenOneRequestFails_shouldBeEmpty() {
        mockEnrollment(userID: "1", type: "TeacherEnrollment", groupID: testData.groupID)
        api.mock(enrollmentRequest(userID: "2"), error: NSError.instructureError("some error"))

        load()

        XCTAssertEqual(testee.teachers, [])
        XCTAssertEqual(testee.message?.title, "some title")
    }

    // MARK: - Message

    func test_message_whenRequestFails_shouldLeaveTheRestInPlace() {
        mockEnrollment(userID: "1", type: "TeacherEnrollment", groupID: testData.otherGroupID)
        mockEnrollment(userID: "2", type: "TeacherEnrollment", groupID: testData.groupID)
        api.mock(
            GetAllAnnouncementsRequest(contextCodes: ["course_\(testData.courseID)"], activeOnly: true, latestOnly: true),
            error: NSError.instructureError("some error")
        )

        load()

        XCTAssertEqual(testee.message, nil)
        XCTAssertEqual(testee.teachers.count, 1)
    }

    // MARK: - Private helpers

    private func load() {
        testee.viewDidAppear()
        drainMainQueue()
    }

    private var teachersRequest: GetSearchRecipientsRequest {
        GetSearchRecipientsRequest(context: .course(testData.courseID), qualifier: .teachers)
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
