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

final class CourseDetailsHeaderViewModelTests: CoreTestCase {

    private static let testData = (
        className: "some class",
        termName: "some term"
    )
    private lazy var testData = Self.testData

    private var testee: CourseDetailsHeaderViewModel!

    override func setUp() {
        super.setUp()
        testee = .init()
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    // MARK: - Class and term

    func test_classAndTerm() {
        testee.courseUpdated(makeCourse())
        XCTAssertEqual(testee.classAndTerm, testData.termName)

        testee.homeroomName = testData.className
        XCTAssertEqual(testee.classAndTerm, "\(testData.className) · \(testData.termName)")
    }

    // MARK: - Student count

    func test_studentCount_shouldBeForTeachersOnly() {
        environment.app = .teacher
        testee.courseUpdated(makeCourse())
        XCTAssertEqual(testee.studentCount, "42 students")

        environment.app = .student
        testee.courseUpdated(makeCourse())
        XCTAssertEqual(testee.studentCount, nil)
    }

    // MARK: - Private helpers

    private func makeCourse() -> Course {
        Course.save(.make(total_students: 42, term: .make(name: testData.termName)), in: databaseClient)
    }
}
