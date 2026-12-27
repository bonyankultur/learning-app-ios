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
import XCTest

final class DisableShareMenuTests: XCTestCase {

    func test_script_shouldAlsoRunInFrames() {
        let webView = CoreWebView(features: [.disableShareMenu])

        let script = webView.configuration.userContentController.userScripts.first { $0.source.contains("-webkit-touch-callout") }

        XCTAssertEqual(script?.isForMainFrameOnly, false)
    }

    func test_page_shouldHaveNoMenuForPicturesAndLinks() {
        let linkDelegate = MockCoreWebViewLinkDelegate()
        let webView = CoreWebView(features: [.disableShareMenu])
        webView.linkDelegate = linkDelegate
        webView.loadHTMLString("<img id=\"picture\">")
        wait(for: [linkDelegate.navigationFinishedExpectation], timeout: 30)
        var drag: String?

        webView.evaluateJavaScript("getComputedStyle(document.getElementById('picture')).webkitUserDrag") { result, _ in drag = result as? String }

        waitUntil(10, shouldFail: true) { drag != nil }
        XCTAssertEqual(drag, "none")
        XCTAssertEqual(webView.allowsLinkPreview, false)
    }
}
