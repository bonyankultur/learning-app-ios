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

final class StudentFileTests: CoreTestCase {

    func test_shareTitle() {
        XCTAssertEqual(StudentFile(kind: .recording, studentName: nil).shareTitle, "Share Recording")
        XCTAssertEqual(StudentFile(kind: .file, studentName: nil).shareTitle, "Share File")
    }

    func test_question_shouldHaveTheFirstName() {
        XCTAssertEqual(StudentFile(kind: .recording, studentName: "Firstname Lastname").question, "Share Firstname’s recording?")
        XCTAssertEqual(StudentFile(kind: .file, studentName: "Firstname").question, "Share Firstname’s file?")

        // WHEN the name ends with the sound of an s
        for name in ["Names", "Namex", "NAMEZ"] {
            // THEN
            XCTAssertEqual(StudentFile(kind: .recording, studentName: name).question, "Share \(name)’ recording?")
            XCTAssertEqual(StudentFile(kind: .file, studentName: name).question, "Share \(name)’ file?")
        }

        // WHEN the teacher must not know the name
        for name in [nil, "", " "] {
            // THEN
            XCTAssertEqual(StudentFile(kind: .recording, studentName: name).question, "Share the student’s recording?")
            XCTAssertEqual(StudentFile(kind: .file, studentName: name).question, "Share the student’s file?")
        }
    }

    func test_askBeforeSharing_shouldShareOnlyAfterYes() throws {
        var shareCount = 0

        StudentFile(kind: .file, studentName: "Firstname").askBeforeSharing(from: UIViewController(), env: environment) { shareCount += 1 }

        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.title, "Share Firstname’s file?")
        XCTAssertEqual(alert.message, "A copy leaves the app. The school can not take it back.")
        XCTAssertEqual(alert.actions.map(\.title), ["Cancel", "Share"])
        XCTAssertEqual(shareCount, 0)

        // WHEN
        (alert.actions[0] as? AlertAction)?.handler?(AlertAction())
        // THEN
        XCTAssertEqual(shareCount, 0)

        // WHEN
        (alert.actions[1] as? AlertAction)?.handler?(AlertAction())
        // THEN
        XCTAssertEqual(shareCount, 1)
    }
}
