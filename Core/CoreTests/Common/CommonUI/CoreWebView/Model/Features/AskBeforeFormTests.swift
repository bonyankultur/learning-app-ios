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

final class AskBeforeFormTests: CoreTestCase {

    private static let testData = (
        reading: URL(string: "https://school.test/courses/1/discussion_topics/7?embed=true")!,
        form: URLRequest(url: URL(string: "https://school.test/courses/1/discussion_topics/7/edit?embed=true")!)
    )
    private lazy var testData = Self.testData

    private var testee: AskBeforeForm!
    private var webView: WebView!
    private var page: UIViewController!

    override func setUp() {
        super.setUp()
        testee = .init()
        webView = .init()
        webView.address = testData.reading
        page = .init()
        page.view.addSubview(webView)
    }

    override func tearDown() {
        testee = nil
        webView = nil
        page = nil
        super.tearDown()
    }

    func test_form_whenNothingIsWritten_shouldOpenWithoutAQuestion() {
        webView.answer = false

        XCTAssertEqual(stops(testData.form), true)

        XCTAssertEqual(webView.requests, [testData.form])
        XCTAssertEqual(router.presented, nil)
        // The web view asks again for its own load, and that one passes.
        XCTAssertEqual(stops(testData.form), false)
    }

    func test_form_whenAnAnswerIsWrittenOrThePageSaysNothing_shouldOpenOnlyWhenThePersonSaysSo() throws {
        for answer in [true, nil] as [Bool?] {
            webView.answer = answer
            webView.requests = []

            XCTAssertEqual(stops(testData.form), true)
            XCTAssertEqual(webView.requests, [])

            let question = try XCTUnwrap(router.presented as? UIAlertController)
            XCTAssertEqual(question.title, "Close without saving?")
            let close = try XCTUnwrap(question.actions.last as? AlertAction)
            close.handler?(close)
            XCTAssertEqual(webView.requests, [testData.form])
            XCTAssertEqual(stops(testData.form), false)
        }
    }

    /// Edit, Cancel, begin an answer, Edit. While a load begins, the web view has the new address already.
    func test_form_whenItOpensASecondTime_shouldAskAgain() {
        webView.goesAtOnce = true
        webView.answer = false
        XCTAssertEqual(stops(testData.form), true)
        XCTAssertEqual(webView.url, testData.form.url)
        XCTAssertEqual(stops(testData.form), false)

        // WHEN the person comes back from the form, and begins an answer
        webView.address = testData.reading
        webView.answer = true
        webView.requests = []

        // THEN
        XCTAssertEqual(stops(testData.form), true)
        XCTAssertEqual(webView.requests, [])
        XCTAssertEqual((router.presented as? UIAlertController)?.title, "Close without saving?")
    }

    func test_form_whenALoadNeverCame_shouldAskAgainAfterTheNextOne() {
        let ends: [() -> Void] = [
            { self.testee.webView(self.webView, didFinish: nil) },
            { self.testee.webView(self.webView, didFail: nil) }
        ]
        for end in ends {
            router.viewControllerCalls = []
            // Two quick taps, and only one load.
            webView.answer = false
            XCTAssertEqual(stops(testData.form), true)
            XCTAssertEqual(stops(testData.form), false)
            XCTAssertEqual(stops(testData.form), true)
            end()

            webView.answer = true
            XCTAssertEqual(stops(testData.form), true)
            XCTAssertNotNil(router.presented)
        }
    }

    func test_otherWays_shouldPass() {
        webView.answer = true

        // WHEN it is another page, or a frame inside the page
        XCTAssertEqual(stops(URLRequest(url: testData.reading)), false)
        XCTAssertEqual(testee.stops(testData.form, isMainFrame: false, in: webView), false)

        // WHEN the form is open already, and it is saved or loads again
        webView.address = testData.form.url
        XCTAssertEqual(stops(URLRequest(url: testData.reading)), false)
        XCTAssertEqual(stops(testData.form), false)
        XCTAssertEqual(router.presented, nil)
    }

    // MARK: - Private helpers

    private func stops(_ request: URLRequest) -> Bool { testee.stops(request, isMainFrame: true, in: webView) }

    private final class WebView: CoreWebView {
        var answer: Bool?
        var address: URL?
        var requests: [URLRequest] = []
        var goesAtOnce = false
        override var url: URL? { address }

        override func askForUnsentText(timeout: TimeInterval, completion: @escaping (Bool?) -> Void) { completion(answer) }

        override func load(_ request: URLRequest) -> WKNavigation? {
            requests.append(request)
            if goesAtOnce { address = request.url }
            return nil
        }
    }
}
