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
@testable import Teacher
import SwiftUI
import TestsFoundation
import XCTest

final class StudentFileShareRowTests: TeacherTestCase {

    private static let rowID = "SpeedGrader.shareFileRow"

    func test_row_shouldBeThereOnlyIfThereIsAFile() {
        let sharer = StudentFileSharer(env: environment)

        // WHEN
        var controller = hostSwiftUIController(VStack { StudentFileShareRow(sharer: sharer) })
        // THEN
        XCTAssertNil(controller.testTree?.find(id: Self.rowID))

        // WHEN
        let submission = Submission.save(.make(submission_type: .online_upload), in: databaseClient)
        sharer.show(submission, file: .save(.make(), in: databaseClient), studentName: nil)
        controller = hostSwiftUIController(VStack { StudentFileShareRow(sharer: sharer) })
        // THEN
        XCTAssertNotNil(controller.testTree?.find(id: Self.rowID))
    }
}
