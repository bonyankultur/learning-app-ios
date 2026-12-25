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
@testable import Parent
import TestsFoundation
import XCTest

final class MessageSubjectTests: ParentTestCase {

    private var course: Course!

    override func setUp() {
        super.setUp()
        Course.make(from: .make(id: "7", name: "class 1", course_code: "code 1"))
        course = Course.make(from: .make(id: "42", name: "name 1", course_code: "code 1/some subject"))
    }

    override func tearDown() {
        course = nil
        super.tearDown()
    }

    func test_text() {
        // WHEN the parent writes from a task
        var testee = MessageSubject.text(child: "some child", course: course, task: "some task")
        // THEN
        XCTAssertEqual(testee, "Regarding: some child, name 1 · class 1, some task")

        // WHEN the parent writes from the course itself
        testee = MessageSubject.text(child: "some child", course: course)
        // THEN
        XCTAssertEqual(testee, "Regarding: some child, name 1 · class 1")
    }
}
