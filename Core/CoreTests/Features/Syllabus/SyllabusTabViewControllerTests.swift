//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import UIKit
import XCTest
@testable import Core
@testable import TestsFoundation

class SyllabusTabViewControllerTests: CoreTestCase {
    lazy var controller = SyllabusTabViewController.create(context: .course("1"), courseID: "1", env: environment)

    func testLayout() {
        api.mock(controller.colors, value: APICustomColors(custom_colors: [
            "course_1": "#f00"
        ]))
        api.mock(controller.course, value: .make(syllabus_body: "not empty"))
        api.mock(controller.settings, value: .make())

        let nav = UINavigationController(rootViewController: controller)
        controller.view.layoutIfNeeded()
        controller.viewWillAppear(false)

        if #available(iOS 26, *) {
            XCTAssertEqual(controller.navigationItem.title, "Course Syllabus")
            XCTAssertEqual(controller.navigationItem.subtitle, "Course One")
        } else {
            XCTAssertEqual(nav.navigationBar.barTintColor?.hexString, "#ed0000")
            let titleView = controller.navigationItem.titleView as? TitleSubtitleView
            XCTAssertEqual(titleView?.title, "Course Syllabus")
            XCTAssertEqual(titleView?.subtitle, "Course One")
        }

        var cell = controller.collectionView(controller.menu!, cellForItemAt: IndexPath(item: 0, section: 0)) as? HorizontalMenuViewController.MenuCell
        XCTAssertEqual(cell?.title?.text, "Syllabus")
        cell = controller.collectionView(controller.menu!, cellForItemAt: IndexPath(item: 1, section: 0)) as? HorizontalMenuViewController.MenuCell
        XCTAssertEqual(cell?.title?.text, "Summary")
    }

    func testLoadErrorShouldNotLookLikeNoSyllabus() {
        api.mock(controller.course, error: NSError.instructureError("some error"))
        api.mock(controller.settings, value: .make())
        controller.view.layoutIfNeeded()
        XCTAssertNotNil(loadErrorView)

        // WHEN the next try gives a good answer
        api.mock(controller.course, value: .make())
        loadErrorView?.didTapRetry()
        // THEN
        XCTAssertNil(loadErrorView)
        XCTAssertEqual(controller.menu?.numberOfItems(inSection: 0), 1)
    }

    func testLoadErrorOfSettingsWhenCourseHasNoSyllabusText() {
        api.mock(controller.course, value: .make())
        api.mock(controller.settings, error: NSError.instructureError("some error"))
        controller.view.layoutIfNeeded()
        XCTAssertNotNil(loadErrorView)

        // WHEN the next try gives a good answer
        api.mock(controller.settings, value: .make())
        loadErrorView?.didTapRetry()
        // THEN
        XCTAssertNil(loadErrorView)
        XCTAssertEqual(controller.menu?.numberOfItems(inSection: 0), 1)
    }

    private var loadErrorView: LoadErrorView? {
        controller.view.subviews.first { $0 is LoadErrorView } as? LoadErrorView
    }

    func testNoSyllabus() {
        api.mock(controller.course, value: .make())
        api.mock(controller.settings, value: .make())
        controller.view.layoutIfNeeded()
        controller.viewWillAppear(false)

        XCTAssertEqual(controller.menu?.numberOfItems(inSection: 0), 1)
        let cell = controller.collectionView(controller.menu!, cellForItemAt: IndexPath(item: 0, section: 0)) as? HorizontalMenuViewController.MenuCell
        XCTAssertEqual(cell?.title?.text, "Summary")
    }

    func testNoSummary() {
        api.mock(controller.course, value: .make(syllabus_body: "not empty"))
        api.mock(controller.settings, value: .make(syllabus_course_summary: false))
        controller.view.layoutIfNeeded()
        controller.viewWillAppear(false)

        XCTAssertEqual(controller.menu?.numberOfItems(inSection: 0), 1)
        let cell = controller.collectionView(controller.menu!, cellForItemAt: IndexPath(item: 0, section: 0)) as? HorizontalMenuViewController.MenuCell
        XCTAssertEqual(cell?.title?.text, "Syllabus")
    }

    func testSummaryAppear() {
        api.mock(controller.course, value: .make(syllabus_body: "not empty"))
        api.mock(controller.settings, value: .make(syllabus_course_summary: false))
        controller.view.layoutIfNeeded()
        controller.viewWillAppear(false)

        XCTAssertEqual(controller.menu?.numberOfItems(inSection: 0), 1)
        api.mock(controller.settings, value: .make(syllabus_course_summary: true))
        controller.settings.refresh(force: true)
        XCTAssertEqual(controller.menu?.numberOfItems(inSection: 0), 2)
    }

    func test_viewDidLoad_whenSyllabusIsSaved_shouldShowItUntilNewAnswerComes() {
        api.mock(controller.course, value: .make(syllabus_body: "text 1"))
        api.mock(controller.settings, value: .make(syllabus_course_summary: false))
        controller.view.layoutIfNeeded()
        let request = api.mock(controller.course, value: .make(syllabus_body: "text 2"))
        request.suspend()

        // WHEN the page opens again
        controller = SyllabusTabViewController.create(context: .course("1"), courseID: "1", env: environment)
        controller.view.layoutIfNeeded()
        // THEN it asks the server and shows the saved syllabus
        XCTAssertGreaterThan(request.queue.count, 0)
        XCTAssertEqual(controller.menu?.numberOfItems(inSection: 0), 1)
        XCTAssertEqual(controller.viewControllers, [controller.syllabus])

        // WHEN the answer comes
        request.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(controller.course.first?.syllabusBody, "text 2")
        XCTAssertEqual(controller.viewControllers, [controller.syllabus])
    }

    func test_viewDidLoad_whenCourseIsSavedWithoutText_shouldWaitForAnswer() {
        // The text's own page opens while the test database still writes the answer, and asks for the course again. Only in a test do both
        // write at the same time, and then the second one deletes the enrollments of the first. So there are none.
        Course.make(from: .make(enrollments: [], syllabus_body: nil))
        let request = api.mock(controller.course, value: .make(enrollments: [], syllabus_body: "text 1"))
        request.suspend()
        api.mock(controller.settings, value: .make(syllabus_course_summary: false))

        controller.view.layoutIfNeeded()
        XCTAssertNil(controller.menu)

        request.resume()
        drainMainQueue()
        XCTAssertEqual(controller.viewControllers, [controller.syllabus])
    }

    func testEditNotAvailableWithoutPermission() {
        api.mock(controller.permissions, value: .make(manage_content: false, manage_course_content_edit: false))
        controller.view.layoutIfNeeded()
        controller.viewWillAppear(false)
        XCTAssertNil(controller.navigationItem.rightBarButtonItem)
    }

    func testEditAvailableForManageContentPermission() {
        api.mock(controller.course, value: .make(syllabus_body: "not empty"))
        api.mock(controller.permissions, value: .make(manage_content: true, manage_course_content_edit: false))

        controller.view.layoutIfNeeded()
        controller.viewWillAppear(false)
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.accessibilityLabel, "Edit")
    }

    func testEditAvailableForManageCourseContentPermission() {
        api.mock(controller.course, value: .make(syllabus_body: "not empty"))
        api.mock(controller.permissions, value: .make(manage_content: false, manage_course_content_edit: true))

        controller.view.layoutIfNeeded()
        controller.viewWillAppear(false)
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.accessibilityLabel, "Edit")
    }

    func testEditButton() {
        api.mock(controller.permissions, value: .make(manage_content: true))
        controller.view.layoutIfNeeded()
        controller.viewDidLoad()
        _ = controller.editButton.target?.perform(controller.editButton.action)
        XCTAssert(router.lastRoutedTo(.parse("courses/1/syllabus/edit")))
    }
}
