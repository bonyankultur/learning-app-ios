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

final class SchoolColorTests: ParentTestCase {

    private var brand: Brand!

    override func setUp() {
        super.setUp()
        brand = Brand.shared
        useBrand(primary: "#0F5F63")
    }

    override func tearDown() {
        Brand.shared = brand
        brand = nil
        super.tearDown()
    }

    // MARK: - Colours

    func test_tappable_shouldBeTheColourOfTheSchool() {
        XCTAssertEqual(SchoolColor.tappable.variantForLightMode, UIColor(hexString: "#0F5F63"))
        XCTAssertEqual(SchoolColor.tappable.hexString(for: .light), Brand.shared.primary.hexString(for: .light))
        XCTAssertEqual(SchoolColor.tappable.hexString(for: .dark), Brand.shared.primary.hexString(for: .dark))
    }

    func test_onTappable_shouldBeReadableInLightAndDarkMode() {
        // A dark, a middle and a light colour of a school
        for primary in ["#0F5F63", "#008EE2", "#FFD54A"] {
            useBrand(primary: primary)
            let text = SchoolColor.onTappable
            let ground = SchoolColor.tappable

            XCTAssertGreaterThanOrEqual(text.variantForLightMode.contrast(against: ground.variantForLightMode), 4.5, primary)
            XCTAssertGreaterThanOrEqual(text.variantForDarkMode.contrast(against: ground.variantForDarkMode), 4.5, primary)
        }
    }

    // MARK: - Pages

    func test_messageButton_shouldBeTheSameOnTaskAndCoursePage() {
        api.mock(GetCourseRequest(courseID: "1"), value: .make())
        let task = ParentAssignmentDetailsViewController.create(
            studentID: "1",
            courseID: "1",
            assignmentID: "1",
            userNotificationCenter: notificationCenter,
            env: env
        )
        let course = CourseDetailsViewController.create(courseID: "1", studentID: "1", env: env)
        task.view.layoutIfNeeded()
        course.view.layoutIfNeeded()
        course.viewDidAppear(false)

        for button in [task.composeButton, course.replyButton] {
            XCTAssertEqual(button?.backgroundColor?.hexString, SchoolColor.tappable.hexString)
            XCTAssertEqual(button?.tintColor.hexString, SchoolColor.onTappable.hexString)
        }
        XCTAssertEqual(course.menuItemSelectedColor?.hexString, SchoolColor.tappable.hexString)
        XCTAssertEqual(
            task.submissionAndFeedbackButton.configuration?.baseForegroundColor?.hexString,
            SchoolColor.tappable.ensureContrast(against: .backgroundLightest).hexString
        )
    }

    func test_courseColor_whenParentLooks_shouldBeTheColourOfTheSchool() {
        let course = Course.make()

        env.app = .parent
        XCTAssertEqual(course.color.hexString, SchoolColor.tappable.hexString)

        env.app = .student
        XCTAssertNotEqual(course.color.hexString, SchoolColor.tappable.hexString)
    }

    // MARK: - Private helpers

    private func useBrand(primary: String) {
        Brand.shared = Brand(response: .make(button_primary_text: "#ffffff", primary: primary), headerImage: nil, institutionLogo: nil)
    }
}
