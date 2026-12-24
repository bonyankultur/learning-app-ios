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

    // MARK: - Private helpers

    private func makeCourse(description: String?) -> Course {
        let course: Course = databaseClient.insert()
        course.publicDescription = description
        return course
    }
}
