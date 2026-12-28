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
import WebKit
import XCTest

final class CancelInFormTests: CoreTestCase {

    private static let button = "document.querySelector('[data-testid=\"announcement-cancel-button\"]')"

    private var webView: CoreWebView!

    override func tearDown() {
        webView.removeFromSuperview()
        webView = nil
        super.tearDown()
    }

    func test_cancel_inAFormOfTheApp_shouldBeHidden() {
        load(.hideCancelInForm)

        XCTAssertEqual(result(of: "getComputedStyle(\(Self.button)).display") as? String, "none")
    }

    func test_cancel_whenNothingIsWritten_shouldLeave() {
        load(.askBeforeCancelInForm)

        _ = result(of: "\(Self.button).click(); true")

        waitUntil(10, shouldFail: true) { hasLeft }
        XCTAssertEqual(router.presented, nil)
    }

    func test_cancel_whenSomethingIsWritten_shouldAskFirst() throws {
        load(.askBeforeCancelInForm)

        _ = result(of: """
            document.querySelector('textarea').dispatchEvent(new InputEvent('input', { bubbles: true }))
            \(Self.button).click()
            true
        """)
        waitUntil(10, shouldFail: true) { router.presented != nil }
        XCTAssertEqual(hasLeft, false)

        let question = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(question.title, "Close without saving?")
        let close = try XCTUnwrap(question.actions.last as? AlertAction)
        close.handler?(close)
        waitUntil(10, shouldFail: true) { hasLeft }
    }

    // MARK: - Private helpers

    private var hasLeft: Bool { result(of: "window.hasLeft === true") as? Bool == true }

    private func load(_ cancel: CoreWebViewFeature) {
        webView = CoreWebView(features: [.rememberFields, cancel])
        window.rootViewController?.view.addSubview(webView)
        webView.loadHTMLString(
            "<textarea></textarea><button data-testid=\"announcement-cancel-button\" onclick=\"window.hasLeft = true\">some title</button>",
            baseURL: URL(string: "https://school.test/courses/1/discussion_topics/7/edit")
        )
        waitUntil(30, shouldFail: true) { !webView.isLoading }
    }

    private func result(of script: String) -> Any? {
        var result: Any?
        let answered = expectation(description: "answered")
        webView.evaluateJavaScript(script) { value, _ in
            result = value
            answered.fulfill()
        }
        wait(for: [answered], timeout: 30)
        return result
    }
}
