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
@testable import Student
import TestsFoundation
import XCTest

final class UrlSubmissionContentViewControllerTests: StudentTestCase {

    func test_description_shouldNameThePictureOnlyIfThereIsOne() {
        // WHEN
        var testee = makeController(attachments: [.make(id: "7")])
        // THEN
        XCTAssertEqual(
            testee.descriptionLabel.text,
            "The submission is a web address. The picture shows how the page looked when it was submitted."
        )
        XCTAssertEqual(testee.previewButton.isEnabled, true)

        // WHEN
        testee = makeController(attachments: [])
        // THEN
        XCTAssertEqual(testee.descriptionLabel.text, "The submission is a web address.")
        XCTAssertEqual(testee.previewButton.isEnabled, false)
    }

    /// The storyboard has a white background, and the text would be white on it in dark mode.
    func test_colors_shouldFollowDarkMode() {
        let testee = makeController(attachments: [])

        XCTAssertEqual(testee.view.backgroundColor, .backgroundLightest)
        XCTAssertEqual(testee.descriptionLabel.textColor, .textDarkest)
    }

    func test_description_whenTheTextIsVeryLarge_shouldGrowAndLetThePageScroll() throws {
        let testee = makeController(attachments: [.make(id: "7")])
        let page = try XCTUnwrap(testee.view.subviews.first as? UIScrollView)
        // The smallest iPhone
        testee.view.frame = CGRect(x: 0, y: 0, width: 375, height: 667)

        // WHEN the text has the usual size
        testee.view.layoutIfNeeded()
        // THEN
        XCTAssertEqual(testee.descriptionLabel.frame.height, 80, accuracy: 1)
        XCTAssertEqual(page.contentSize.height, page.bounds.height, accuracy: 1)

        // WHEN
        testee.descriptionLabel.font = .systemFont(ofSize: 60)
        testee.view.layoutIfNeeded()
        // THEN
        let width = testee.descriptionLabel.frame.width
        let needed = testee.descriptionLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        XCTAssertGreaterThan(needed, 80)
        XCTAssertGreaterThanOrEqual(testee.descriptionLabel.frame.height, needed - 1)
        XCTAssertGreaterThan(page.contentSize.height, page.bounds.height)
        XCTAssertGreaterThanOrEqual(testee.previewButton.frame.height, 199)
    }

    // MARK: - Private helpers

    private func makeController(attachments: [APIFile]) -> UrlSubmissionContentViewController {
        let submission = Submission.make(from: .make(attachments: attachments), in: databaseClient)
        let controller = UrlSubmissionContentViewController.create(submission: submission)
        controller.loadViewIfNeeded()
        return controller
    }
}
