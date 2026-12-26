//
// This file is part of Canvas.
// Copyright (C) 2024-present  Instructure, Inc.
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
import XCTest
import WebKit
import TestsFoundation

class ParentSubmissionInteractorTests: ParentTestCase {

    func testLoadsParentSubmissionWebsite() throws {
        let parentID = "parentID"
        let studentID = "studentID"
        let host = "some-school.example"
        let loginSession = LoginSession(
            baseURL: URL(string: "https://\(host)/api/v1")!,
            userID: parentID,
            userName: "Test Parent"
        )
        let assignmentURL = URL(string: "https://\(host)/assignment/123/submissions")!
        let authenticatedSessionURL = URL(string: "https://authenticated?display=borderless")!
        let expectedSessionURL = URL(string: "https://authenticated?embedded=true")!
        let sessionRequested = expectation(description: "sessionRequested")
        api.mock(GetWebSessionRequest(to: assignmentURL)) { _ in
            sessionRequested.fulfill()
            let response = GetWebSessionRequest.Response(
                session_url: authenticatedSessionURL,
                requires_terms_acceptance: false
            )
            return (response, nil, nil)
        }

        let mockWebView = MockWebView()

        let testee = ParentSubmissionInteractorLive(
            assignmentHtmlURL: assignmentURL,
            observedUserID: studentID,
            loginSession: loginSession,
            api: api
        )

        // WHEN
        XCTAssertFinish(testee.loadParentFeedbackView(webView: mockWebView), timeout: 30)

        // THEN
        wait(for: [sessionRequested], timeout: 1)
        waitUntil(30, shouldFail: true) { mockWebView.cookiesAtLoad != nil }
        let cookies = try XCTUnwrap(mockWebView.cookiesAtLoad)
        // The log then shows how this iOS writes a cookie. All names here are invented.
        print("COOKIES when the page starts to load:", cookies)
        let cookie = try XCTUnwrap(cookies.first { $0.name == "k5_observed_user_for_\(parentID)" })
        // Only what the server needs. The version and the other fields belong to the system, and they can change with it.
        XCTAssertEqual(cookie.value, studentID)
        XCTAssertEqual(cookie.domain, host)
        XCTAssertEqual(cookie.path, "/")
        XCTAssertEqual(mockWebView.receivedRequestToLoad, URLRequest(url: expectedSessionURL))
        XCTAssertEqual(mockWebView.isLoadingChecked, true)
    }
}

private class MockWebView: WKWebView {
    private(set) var receivedRequestToLoad: URLRequest?
    private(set) var isLoadingChecked = false
    /// The page needs the cookie with its first request, so a cookie that comes later does not count.
    private(set) var cookiesAtLoad: [HTTPCookie]?

    init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        super.init(frame: .zero, configuration: config)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isLoading: Bool {
        isLoadingChecked = true
        return false
    }

    override func load(_ request: URLRequest) -> WKNavigation? {
        receivedRequestToLoad = request
        configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] in self?.cookiesAtLoad = $0 }
        return nil
    }
}
