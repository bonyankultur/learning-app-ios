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
import TestsFoundation
import XCTest

final class ContextCardHeaderViewTests: CoreTestCase {

    private static let testData = (
        courseName: "some course",
        sectionName: "some section"
    )
    private lazy var testData = Self.testData

    func test_sectionName_shouldBeThereOnlyIfItSaysMoreThanTheCourse() {
        // WHEN it has a name of its own
        XCTAssertEqual(makeView(sectionName: testData.sectionName).sectionName, testData.sectionName)

        // WHEN it has the name of the course
        XCTAssertEqual(makeView(sectionName: testData.courseName).sectionName, nil)
        XCTAssertEqual(makeView(sectionName: testData.courseName + " ").sectionName, nil)

        // WHEN the person is in another section
        XCTAssertEqual(makeView(sectionName: testData.sectionName, sectionID: "42").sectionName, nil)
    }

    // MARK: - Private helpers

    private func makeView(sectionName: String, sectionID: ID = "7") -> ContextCardHeaderView {
        ContextCardHeaderView(
            user: .make(),
            course: .make(from: .make(name: testData.courseName)),
            sections: [.make(from: .make(id: sectionID, name: sectionName))],
            enrollment: .make(from: .make(course_section_id: "7")),
            showLastActivity: false
        )
    }
}
