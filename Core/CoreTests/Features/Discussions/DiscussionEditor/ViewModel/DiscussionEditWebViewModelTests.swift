//
// This file is part of Canvas.
// Copyright (C) 2025-present  Instructure, Inc.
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
import UIKit
import WebKit
import XCTest

class DiscussionEditWebViewModelTests: CoreTestCase {
    private let discussionId = "123"

    func test_init_discussion() {
        let viewModel = DiscussionEditWebViewModel(
            discussionId: discussionId,
            isAnnouncement: false,
            router: router
        )

        XCTAssertEqual(viewModel.urlPathComponent, "/discussion_topics/\(discussionId)/edit")
        XCTAssertEqual(viewModel.navigationBarTitle, String(localized: "Edit Discussion", bundle: .core))
        XCTAssertEqual(viewModel.queryItems, [])
    }

    func test_init_announcement() {
        let viewModel = DiscussionEditWebViewModel(
            discussionId: discussionId,
            isAnnouncement: true,
            router: router
        )

        XCTAssertEqual(viewModel.urlPathComponent, "/discussion_topics/\(discussionId)/edit")
        XCTAssertEqual(viewModel.navigationBarTitle, String(localized: "Edit Announcement", bundle: .core))
        XCTAssertEqual(viewModel.queryItems, [])
    }

    // MARK: - Close

    func test_cancelButton_whenNothingIsWritten_shouldClose() {
        let host = UIViewController()

        makeViewModel().leadingNavigationButton(host: host)?.action()

        XCTAssertEqual(router.dismissed, host)
    }

    func test_cancelButton_whenSomethingIsWritten_shouldAskFirst() {
        let host = UIViewController()
        let webView = DiscussionPageStub.WebView()
        webView.answer = true
        host.view.addSubview(webView)

        makeViewModel().leadingNavigationButton(host: host)?.action()

        XCTAssertEqual(router.dismissed, nil)
        XCTAssertEqual((router.presented as? UIAlertController)?.title, "Close without saving?")
    }

    func test_page_whenTheChangeIsSaved_shouldClose() {
        let host = UIViewController()
        let webView = PageAt()
        host.view.addSubview(webView)

        // WHEN the form itself loads
        webView.page = URL(string: "/courses/1/discussion_topics/123/edit")
        makeViewModel().webView(webView, didStartProvisionalNavigation: nil)
        // THEN
        XCTAssertEqual(router.dismissed, nil)

        // WHEN Canvas shows the discussion
        webView.page = URL(string: "/courses/1/discussion_topics/123")
        makeViewModel().webView(webView, didStartProvisionalNavigation: nil)
        // THEN
        XCTAssertEqual(router.dismissed, host)
    }

    // MARK: - Private helpers

    private func makeViewModel() -> DiscussionEditWebViewModel {
        DiscussionEditWebViewModel(discussionId: discussionId, isAnnouncement: false, router: router)
    }

    private final class PageAt: WKWebView {
        var page: URL?
        override var url: URL? { page }
    }
}
