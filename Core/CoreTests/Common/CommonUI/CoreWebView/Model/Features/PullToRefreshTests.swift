//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

class PullToRefreshTests: XCTestCase {

    func testRefreshControlAdded() {
        let webView = CoreWebView(features: [.pullToRefresh])

        guard refreshControl(for: webView) != nil else {
            return XCTFail("No refresh control found")
        }

        XCTAssertEqual(webView.scrollView.bounces, true)
    }

    func testReloadsWebView() {
        let mockWebView = MockCoreWebView(features: [.pullToRefresh])

        guard let refreshControl = refreshControl(for: mockWebView) else {
            return XCTFail("No refresh control found")
        }

        mockWebView.answer = false
        refreshControl.sendActions(for: .valueChanged)
        XCTAssertTrue(mockWebView.reloadCalled)
    }

    func test_refresh_whenThePersonHasWrittenOrThePageDoesNotAnswer_shouldNotLoadAgain() throws {
        for answer in [true, nil] as [Bool?] {
            let webView = MockCoreWebView(features: [.pullToRefresh])
            webView.answer = answer

            try XCTUnwrap(refreshControl(for: webView)).sendActions(for: .valueChanged)

            XCTAssertEqual(webView.reloadCalled, false)
        }
    }

    func test_refresh_whenAFormStandsInThePage_shouldNotLoadAgain() throws {
        let webView = MockCoreWebView(features: [.pullToRefresh])
        webView.answer = false
        webView.page = URL(string: "https://school.test/courses/1/discussion_topics/7/edit")

        try XCTUnwrap(refreshControl(for: webView)).sendActions(for: .valueChanged)

        XCTAssertEqual(webView.reloadCalled, false)
    }

    func refreshControl(for webView: CoreWebView) -> UIRefreshControl? {
        for case let refresh as UIRefreshControl in webView.scrollView.subviews {
            return refresh
        }

        return nil
    }
}

class MockCoreWebView: CoreWebView {
    private(set) var reloadCalled = false
    var answer: Bool?
    var page: URL?
    override var url: URL? { page }

    override func askForUnsentText(timeout: TimeInterval, completion: @escaping (Bool?) -> Void) { completion(answer) }

    public override func reload() -> WKNavigation? {
        reloadCalled = true
        return nil
    }
}
