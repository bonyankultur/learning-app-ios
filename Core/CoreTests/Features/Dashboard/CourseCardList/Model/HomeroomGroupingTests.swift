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

final class HomeroomGroupingTests: CoreTestCase {

    // MARK: - Is homeroom

    func test_isHomeroom_shouldComeFromTheCard() {
        DashboardCard.save(.make(id: "7", isHomeroom: true), position: 0, in: databaseClient)
        DashboardCard.save(.make(id: "42", isHomeroom: false), position: 1, in: databaseClient)

        XCTAssertEqual(DashboardCard.isHomeroom(courseID: "7", in: databaseClient), true)
        XCTAssertEqual(DashboardCard.isHomeroom(courseID: "42", in: databaseClient), false)
        XCTAssertEqual(DashboardCard.isHomeroom(courseID: "100", in: databaseClient), false)
    }

    // MARK: - Is for small children

    func test_isForSmallChildren_shouldReadAgesAtTheEndOfTheDescription() {
        XCTAssertEqual(makeCourse(description: "some text 10:00 · 4–7 år").isForSmallChildren, true)
        XCTAssertEqual(makeCourse(description: "some text 4 - 7 år ").isForSmallChildren, true)
        XCTAssertEqual(makeCourse(description: "some text 12–18 år").isForSmallChildren, false)
        XCTAssertEqual(makeCourse(description: "4–7 år some text").isForSmallChildren, false)
        XCTAssertEqual(makeCourse(description: "some text").isForSmallChildren, false)
        XCTAssertEqual(makeCourse(description: nil).isForSmallChildren, false)
    }

    // MARK: - Homeroom of a course

    func test_homeroom_shouldComeFromTheCourseCode() {
        let homeroom = Course.save(.make(id: "7", course_code: "code 1"), in: databaseClient)
        let course = Course.save(.make(id: "42", course_code: "code 1/some subject"), in: databaseClient)
        let otherCourse = Course.save(.make(id: "100", course_code: "code 10/some subject"), in: databaseClient)
        let courses = [homeroom, course, otherCourse]

        XCTAssertEqual(course.homeroom(in: courses), homeroom)
        XCTAssertEqual(homeroom.homeroom(in: courses), nil)
        XCTAssertEqual(otherCourse.homeroom(in: courses), nil)
    }

    // MARK: - Name with class

    func test_nameWithClass_shouldTakeTheClassFromTheCards() {
        saveCard(id: "7", code: "code 1", name: "class 1", isHomeroom: true)
        saveCard(id: "8", code: "code 10", name: "class 10", isHomeroom: true)
        saveCard(id: "9", code: "code 2", name: "no class", isHomeroom: false)

        XCTAssertEqual(saveCourse(id: "42", code: "code 1/some subject").nameWithClass, "name 42 · class 1")
        XCTAssertEqual(saveCourse(id: "43", code: "code 10/some subject").nameWithClass, "name 43 · class 10")
        XCTAssertEqual(saveCourse(id: "44", code: "code 2/some subject").nameWithClass, "name 44")
        XCTAssertEqual(saveCourse(id: "45", code: "some code").nameWithClass, "name 45")
    }

    func test_nameWithClass_whenCourseIsAClass_shouldBeOnlyItsName() {
        saveCard(id: "7", code: "code 1", name: "name 7", isHomeroom: true)

        XCTAssertEqual(saveCourse(id: "7", code: "code 1").nameWithClass, "name 7")
    }

    func test_nameWithClass_whenThereAreNoCards_shouldTakeTheClassFromTheCourses() {
        saveCourse(id: "7", code: "code 1")

        XCTAssertEqual(saveCourse(id: "42", code: "code 1/some subject").nameWithClass, "name 42 · name 7")
    }

    func test_nameWithClass_whenNameOrCodeIsMissing() {
        saveCard(id: "7", code: "code 1", name: "class 1", isHomeroom: true)

        // WHEN
        var course = Course.save(.make(id: "42", name: nil, course_code: "code 1/some subject"), in: databaseClient)
        // THEN
        XCTAssertEqual(course.nameWithClass, nil)

        // WHEN
        course = Course.save(.make(id: "43", name: "name 43", course_code: nil), in: databaseClient)
        // THEN
        XCTAssertEqual(course.nameWithClass, "name 43")
    }

    // MARK: - Private helpers

    private func saveCard(id: ID, code: String, name: String, isHomeroom: Bool) {
        DashboardCard.save(.make(courseCode: code, id: id, isHomeroom: isHomeroom, shortName: name), position: 0, in: databaseClient)
    }

    @discardableResult
    private func saveCourse(id: ID, code: String) -> Course {
        Course.save(.make(id: id, name: "name \(id.value)", course_code: code), in: databaseClient)
    }

    private func makeCourse(description: String?) -> Course {
        let course: Course = databaseClient.insert()
        course.publicDescription = description
        return course
    }
}
