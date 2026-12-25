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

import XCTest
@testable import Core
import TestsFoundation
import WebKit

class SyllabusViewControllerTests: CoreTestCase {
    class MockWebView: CoreWebView {
        var html: String = ""
        open override func loadHTMLString(_ string: String, baseURL: URL? = AppEnvironment.shared.currentSession?.baseURL) -> WKNavigation? {
            html = string
            return super.loadHTMLString(string, baseURL: baseURL)
        }

        var tellTextIsDrawn: (() -> Void)?
        override func whenTextIsDrawn(_ completion: @escaping () -> Void) {
            tellTextIsDrawn = completion
        }
    }

    lazy var controller = SyllabusViewController.create(courseID: "1", env: environment)

    func testLayout() {
        let html = "<body>hello world</body>"
        let webView = MockWebView(features: [])
        api.mock(controller.courses, value: .make(syllabus_body: html))

        controller.webView = webView
        controller.view.layoutIfNeeded()
        XCTAssertEqual(webView.html, html)

        api.mock(controller.courses, value: .make(syllabus_body: "syllabus"))
        controller.webView.scrollView.refreshControl?.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(webView.html, "syllabus")
    }

    func test_viewDidLoad_whenSyllabusIsSaved_shouldAskAgainAndNotReloadTheSameText() {
        Course.make(from: .make(syllabus_body: "text 1"))
        let request = api.mock(controller.courses, value: .make(syllabus_body: "text 1"))
        request.suspend()
        let webView = MockWebView(features: [])
        controller.webView = webView

        controller.view.layoutIfNeeded()
        drainMainQueue()
        XCTAssertEqual(request.queue.count, 1)
        XCTAssertEqual(webView.html, "text 1")

        // WHEN the answer has the same text
        webView.html = "not loaded again"
        request.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(webView.html, "not loaded again")
    }

    // MARK: - Spinner

    func test_spinner_whenWaitIsShort_shouldNotShow() {
        let webView = MockWebView(features: [])
        controller.webView = webView
        api.mock(controller.courses, value: .make(syllabus_body: "text 1"))

        controller.view.layoutIfNeeded()
        XCTAssertEqual(controller.spinnerView.isHidden, true)
        webView.webView(webView, didCommit: controller.textNavigation)
        webView.tellTextIsDrawn?()
        RunLoop.current.run(until: Date() + SyllabusViewController.spinnerDelay + 0.1)

        XCTAssertEqual(controller.spinnerView.isHidden, true)
    }

    func test_spinner_whenWaitIsLong_shouldShowUntilTheTextIsDrawn() {
        let webView = MockWebView(features: [])
        controller.webView = webView
        let request = api.mock(controller.courses, value: .make(syllabus_body: "text 1"))
        request.suspend()

        // WHEN
        controller.view.layoutIfNeeded()
        // THEN
        XCTAssertEqual(controller.spinnerView.isHidden, true)
        waitUntil(5, shouldFail: true) { controller.spinnerView.isHidden == false }

        // WHEN the text is there but not drawn
        request.resume()
        // THEN
        XCTAssertEqual(controller.spinnerView.isHidden, false)

        // WHEN the page has arrived but its text is not drawn
        webView.webView(webView, didCommit: controller.textNavigation)
        // THEN
        XCTAssertEqual(controller.spinnerView.isHidden, false)
        XCTAssertEqual(webView.alpha, 0)

        // WHEN
        webView.tellTextIsDrawn?()
        // THEN
        XCTAssertEqual(controller.spinnerView.isHidden, true)
        XCTAssertEqual(webView.alpha, 1)
    }

    func test_spinner_shouldHaveTheColourOfTheSchool() {
        controller.view.tintColor = .textDanger

        XCTAssertEqual(controller.spinnerView.fill.strokeColor, Brand.shared.primary.cgColor)
    }

    func test_didCommit_whenItIsThePreparedPage_shouldNotCountAsTheText() {
        let webView = MockWebView(features: [])
        controller.webView = webView
        api.mock(controller.courses, value: .make(syllabus_body: "text 1"))
        let preparedPage = webView.loadHTMLString("prepared page")

        controller.view.layoutIfNeeded()
        webView.webView(webView, didCommit: preparedPage)

        XCTAssertNotNil(controller.textNavigation)
        XCTAssertNil(webView.tellTextIsDrawn)
    }

    // MARK: - No text

    func test_emptyMessage_whenCourseHasNoText_shouldShowUntilThereIsOne() {
        api.mock(controller.courses, value: .make(syllabus_body: nil))

        // WHEN
        controller.view.layoutIfNeeded()
        // THEN
        XCTAssertNotNil(controller.emptyViewController?.view.superview)
        XCTAssertEqual(controller.spinnerView.isHidden, true)

        // WHEN the next answer has a text
        api.mock(controller.courses, value: .make(syllabus_body: "text 1"))
        controller.webView.scrollView.refreshControl?.sendActions(for: .primaryActionTriggered)
        // THEN
        XCTAssertNil(controller.emptyViewController)
    }

    func test_error_whenCourseIsSavedWithoutText_shouldNotSayThatThereIsNone() {
        Course.make(from: .make(syllabus_body: nil))
        api.mock(controller.courses, error: NSError.internalError())

        controller.view.layoutIfNeeded()

        XCTAssertEqual(controller.view.subviews.contains { $0 is LoadErrorView }, true)
        XCTAssertNil(controller.emptyViewController)
        XCTAssertEqual(controller.spinnerView.isHidden, true)
    }
}
