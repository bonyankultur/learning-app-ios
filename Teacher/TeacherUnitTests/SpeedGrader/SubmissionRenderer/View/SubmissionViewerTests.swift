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

final class SubmissionViewerTests: TeacherTestCase {

    override func setUp() {
        super.setUp()
        environment.app = .teacher
    }

    func test_file_whenAStudentHasHandedItIn_shouldHaveNoBarToShareIt() throws {
        let assignment = Assignment.save(.make(), in: databaseClient, updateSubmission: false, updateScoreStatistics: false)
        let submission = Submission.save(
            .make(attachments: [.make(id: "7", filename: "some_name.pdf", contentType: "application/pdf", mime_class: "pdf")], submission_type: .online_upload),
            in: databaseClient
        )

        let controller = hostSwiftUIController(
            SubmissionViewer(assignment: assignment, submission: submission, fileID: "7", handleRefresh: nil)
                .environment(\.appEnvironment, environment)
        )
        waitUntil(5, shouldFail: true) { filePage(in: controller) != nil }

        let page = try XCTUnwrap(filePage(in: controller))
        page.loadViewIfNeeded()
        XCTAssertEqual(page.fileID, "7")
        XCTAssertEqual(page.canEdit, false)
        XCTAssertEqual(page.toolbar.isHidden, true)
    }

    // MARK: - Private helpers

    private func filePage(in controller: UIViewController) -> FileDetailsViewController? {
        controller.findAllChildViewControllers(ofType: FileDetailsViewController.self).first
    }
}
