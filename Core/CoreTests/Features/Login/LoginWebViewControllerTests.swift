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

import Foundation
import WebKit
@testable import Core
import TestsFoundation
import XCTest

class LoginWebViewControllerTests: CoreTestCase {
    var opened: URL?
    var loggedIn: LoginSession?
    let url = URL(string: "https://localhost")!
    lazy var controller = LoginWebViewController.create(loginDelegate: self, method: .normalLogin)

    override func setUp() {
        super.setUp()
        UserDefaults.standard.set(["host": "localhost", "clientID": "1", "clientSecret": "s"], forKey: SchoolLogin.key)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: SchoolLogin.key)
        super.tearDown()
    }

    func testLayout() {
        controller.view.layoutIfNeeded()
        controller.viewWillAppear(false)
        XCTAssertEqual(controller.view.backgroundColor, .backgroundLightest)
        XCTAssertEqual(controller.webView.url, URL(string: "https://localhost/login/oauth2/auth?client_id=1&response_type=code&redirect_uri=https://localhost/canvas/login&mobile=1"))
    }

    func test_webView_shouldNotKeepTheLoginOfTheLastPerson() {
        XCTAssertEqual(controller.webView.configuration.websiteDataStore.isPersistent, false)
    }

    // MARK: - Page to the edges

    func test_layout_withoutThemeColor_shouldStayBelowTheBar() {
        showInWindow()

        controller.usePageColor(nil)
        controller.view.layoutIfNeeded()

        XCTAssertGreaterThan(controller.view.safeAreaInsets.top, 0)
        XCTAssertEqual(controller.webView.frame, controller.view.safeAreaLayoutGuide.layoutFrame)
        XCTAssertEqual(controller.preferredStatusBarStyle, .default)
    }

    func test_layout_withThemeColor_shouldGoToTheEdges() {
        showInWindow()
        controller.usePageColor(nil)

        controller.usePageColor(.yellow)
        controller.view.layoutIfNeeded()

        XCTAssertEqual(controller.webView.frame, controller.view.bounds)
        XCTAssertEqual(controller.webView.scrollView.contentInsetAdjustmentBehavior, .never)
    }

    func test_statusBar_shouldBeReadableOnThePage() {
        let navigation = LoginNavigationController(rootViewController: controller)
        controller.view.layoutIfNeeded()
        XCTAssertEqual(navigation.childForStatusBarStyle, nil)

        // WHEN the page is light
        controller.usePageColor(UIColor(hexString: "#F8DA5B"))
        // THEN
        XCTAssertEqual(controller.preferredStatusBarStyle, .darkContent)
        XCTAssertEqual(navigation.childForStatusBarStyle, controller)

        // WHEN the page is dark
        controller.usePageColor(UIColor(hexString: "#1D2B24"))
        // THEN
        XCTAssertEqual(controller.preferredStatusBarStyle, .lightContent)
        XCTAssertEqual(navigation.childForStatusBarStyle, controller)
    }

    func test_page_shouldGoToTheEdgesOnlyWithThemeColorAndCover() {
        showInWindow()

        // WHEN the page covers the edges and has a colour
        load(themeColor: "#F8DA5B", viewport: "width=device-width, viewport-fit=cover")
        // THEN
        waitUntil(30, shouldFail: true) { controller.preferredStatusBarStyle == .darkContent }
        XCTAssertEqual(isPageAtTheEdges, true)

        // WHEN the next page has only a colour, as Canvas's own pages
        load(themeColor: "#1D2B24", viewport: "width=device-width")
        // THEN
        waitUntil(30, shouldFail: true) { !isPageAtTheEdges }
        waitUntil(30, shouldFail: true) { !controller.webView.isLoading && controller.webView.themeColor != nil }
        XCTAssertEqual(isPageAtTheEdges, false)
        XCTAssertEqual(controller.preferredStatusBarStyle, .default)

        // WHEN the next page covers the edges again
        load(themeColor: "#F8DA5B", viewport: "width=device-width, viewport-fit=cover")
        // THEN
        waitUntil(30, shouldFail: true) { isPageAtTheEdges }
        waitUntil(30, shouldFail: true) { controller.preferredStatusBarStyle == .darkContent }

        // WHEN the next page has no colour
        load(themeColor: nil, viewport: "width=device-width, viewport-fit=cover")
        // THEN
        waitUntil(30, shouldFail: true) { !isPageAtTheEdges }
        XCTAssertEqual(controller.preferredStatusBarStyle, .default)
    }

    private var isPageAtTheEdges: Bool {
        controller.view.layoutIfNeeded()
        return controller.webView.frame == controller.view.bounds
    }

    private func load(themeColor: String?, viewport: String) {
        let color = themeColor.map { "<meta name=\"theme-color\" content=\"\($0)\">" } ?? ""
        controller.webView.loadHTMLString(
            "<html><head><meta name=\"viewport\" content=\"\(viewport)\">\(color)</head><body>some text</body></html>",
            baseURL: url
        )
    }

    // MARK: - Keyboard

    func test_keyCommands_shouldMoveTheFocusOnlyWhileThePageIsInFront() {
        XCTAssertEqual(controller.keyCommands ?? [], [])

        // WHEN the page is in front
        let navigation = showInWindow()
        window.isHidden = false
        // There is no server, and its error must not come in the middle of the test.
        controller.webView.stopLoading()
        // THEN
        XCTAssertEqual(controller.keyCommands?.map(\.input), ["\t", "\t"])
        XCTAssertEqual(controller.keyCommands?.map(\.modifierFlags), [[], .shift])

        // WHEN a message is over it
        navigation.present(UIViewController(), animated: false)
        // THEN
        XCTAssertEqual(controller.keyCommands ?? [], [])
        navigation.dismiss(animated: false)
        waitUntil(5, shouldFail: true) { controller.keyCommands?.count == 2 }

        // WHEN the login page could not load
        controller.webView(controller.webView, didFailProvisionalNavigation: nil, withError: URLError(.timedOut))
        // THEN
        XCTAssertEqual(controller.keyCommands ?? [], [])
        controller.webView(controller.webView, didCommit: nil)
        XCTAssertEqual(controller.keyCommands?.count, 2)

        // WHEN the next page is open
        navigation.pushViewController(UIViewController(), animated: false)
        // THEN
        XCTAssertEqual(controller.keyCommands ?? [], [])
        window.isHidden = true
    }

    func test_focusNextField_shouldMoveTheFocusOnlyWhileThePageIsInFront() {
        let navigation = showInWindow()
        window.isHidden = false
        controller.webView.loadHTMLString("<form><input id=\"name\"><input id=\"password\"></form>", baseURL: url)
        waitUntil(30, shouldFail: true) { focusedID == "" }

        controller.focusNextField()
        waitUntil(30, shouldFail: true) { focusedID == "name" }
        controller.focusNextField()
        waitUntil(30, shouldFail: true) { focusedID == "password" }
        controller.focusPreviousField()
        waitUntil(30, shouldFail: true) { focusedID == "name" }

        // WHEN a message is over it
        navigation.present(UIViewController(), animated: false)
        controller.focusNextField()
        // THEN
        XCTAssertEqual(focusedID, "name")
        window.isHidden = true
    }

    /// Nil until the form is there.
    private var focusedID: String? {
        var id: String?
        let done = expectation(description: "Page has answered")
        controller.webView.evaluateJavaScript("document.querySelector('#name') && document.activeElement.id") { answer, _ in
            id = answer as? String
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        return id
    }

    func test_toolbar_shouldNotHaveASecondBackButton() {
        let navigation = showInWindow()

        controller.viewWillAppear(false)

        XCTAssertEqual(navigation.isToolbarHidden, true)
        XCTAssertEqual(controller.toolbarItems?.isEmpty ?? true, true)
    }

    // MARK: - Load error

    func test_loadError_whenNoPageHasLoaded_shouldOfferToLoadAgain() {
        controller.view.layoutIfNeeded()
        XCTAssertEqual(loadErrorView, nil)

        // WHEN the server does not answer
        controller.webView(controller.webView, didFailProvisionalNavigation: nil, withError: URLError(.cannotConnectToHost))
        // THEN
        XCTAssertNotNil(loadErrorView)
        XCTAssertEqual(router.presented, nil)

        // WHEN the person loads again
        loadErrorView?.didTapRetry()
        // THEN
        XCTAssertEqual(loadErrorView, nil)
        XCTAssertEqual(controller.webView.url?.path, "/login/oauth2/auth")

        // WHEN it fails again, and then a page comes
        controller.webView(controller.webView, didFailProvisionalNavigation: nil, withError: URLError(.timedOut))
        XCTAssertNotNil(loadErrorView)
        controller.webView(controller.webView, didCommit: nil)
        // THEN
        XCTAssertEqual(loadErrorView, nil)
    }

    func test_loadError_whenLoginPageHasLoaded_shouldNotCoverIt() {
        controller.view.layoutIfNeeded()
        controller.webView(controller.webView, didCommit: nil)

        controller.webView(controller.webView, didFailProvisionalNavigation: nil, withError: URLError(.cannotConnectToHost))

        XCTAssertEqual(loadErrorView, nil)
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "Could not connect. Try again in a while.")
    }

    func test_loadError_whenLoadWasCancelled_shouldNotShow() {
        controller.view.layoutIfNeeded()

        controller.webView(controller.webView, didFailProvisionalNavigation: nil, withError: URLError(.cancelled))

        XCTAssertEqual(loadErrorView, nil)
        XCTAssertEqual(router.presented, nil)
    }

    @discardableResult
    private func showInWindow() -> UINavigationController {
        let navigation = UINavigationController(rootViewController: controller)
        window.rootViewController = navigation
        window.layoutIfNeeded()
        return navigation
    }

    private var loadErrorView: LoadErrorView? {
        controller.view.subviews.first { $0 is LoadErrorView } as? LoadErrorView
    }

    func testPreloaded() {
        controller.mdmLogin = MDMLogin(host: "localhost", username: "u", password: "p")
        controller.mobileVerifyModel = APIVerifyClient(authorized: true, base_url: url, client_id: "1", client_secret: "s")
        controller.view.layoutIfNeeded()
        let urlExpectation = expectation(description: "")
        let observation = controller.webView.observe(\.url, options: .new) { _, change in
            if let newUrlValue = change.newValue, let newUrl = newUrlValue,
               newUrl.absoluteString == "https://localhost/?username=u&password=p" {
                urlExpectation.fulfill()
            }
        }
        controller.webView.loadHTMLString("""
        <!doctype html>
        <form action="/" method="GET" id="login_form">
        <input type="text" name="username" />
        <input type="password" name="password" />
        <input type="submit" />
        </form>
        """, baseURL: url)
        // On a slow machine the process of a web view alone can need more than eight seconds to start.
        wait(for: [urlExpectation], timeout: 30)
        observation.invalidate()
    }

    func testRedirectFlow() {
        controller.view.layoutIfNeeded()
        let action = MockAction()
        action.mockRequest = URLRequest(url: URL(string: "data:text/plain,")!)
        controller.webView(controller.webView, decidePolicyFor: action) { policy in
            XCTAssertEqual(policy, .allow)
        }

        action.mockRequest = URLRequest(url: URL(string: "https://some.domain.com")!)
        controller.webView(controller.webView, decidePolicyFor: action) { policy in
            XCTAssertEqual(policy, .allow)
        }

        action.mockRequest = URLRequest(url: URL(string: "about:blank")!)
        controller.webView(controller.webView, decidePolicyFor: action) { policy in
            XCTAssertEqual(policy, .cancel)
        }

        api.mock(PostLoginOAuthRequest(client: controller.mobileVerifyModel!, code: "c"))
        action.mockRequest = URLRequest(url: URL(string: "https://localhost/canvas/login?code=c")!)
        controller.webView(controller.webView, decidePolicyFor: action) { policy in
            XCTAssertEqual(policy, .cancel)
        }
        XCTAssertNotNil(router.presented)

        api.mock(PostLoginOAuthRequest(client: controller.mobileVerifyModel!, code: "c"), value: .make())
        action.mockRequest = URLRequest(url: URL(string: "https://localhost/canvas/login?code=c")!)
        controller.webView(controller.webView, decidePolicyFor: action) { policy in
            XCTAssertEqual(policy, .cancel)
        }
        XCTAssertNotNil(loggedIn)
        XCTAssert(router.viewControllerCalls.last?.0 is LoadingViewController)

        action.mockRequest = URLRequest(url: URL(string: "https://localhost/canvas/login?error=access_denied")!)
        controller.webView(controller.webView, decidePolicyFor: action) { policy in
            XCTAssertEqual(policy, .cancel)
        }
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "Authentication failed. Most likely the user denied the request for access.")

        action.mockRequest = URLRequest(url: URL(string: "https://localhost/canvas/login?error=false")!)
        controller.webView(controller.webView, decidePolicyFor: action) { policy in
            XCTAssertEqual(policy, .allow)
        }
    }

    func testLocaleIsSetOnLogin() {
        controller.view.layoutIfNeeded()
        let action = MockAction()
        let token = APIOAuthToken(
            access_token: "token",
            refresh_token: "refresh",
            token_type: "Bearer",
            user: APIOAuthUser(
                id: "1",
                name: "john doe",
                effective_locale: "pt",
                email: nil),
            real_user: nil,
            expires_in: nil,
            canvas_region: "us-east-1"
        )
        api.mock(PostLoginOAuthRequest(client: controller.mobileVerifyModel!, code: "c"), value: token)
        action.mockRequest = URLRequest(url: URL(string: "https://localhost/canvas/login?code=c")!)
        controller.webView(controller.webView, decidePolicyFor: action) { [weak self] _ in
            XCTAssertEqual(self?.loggedIn?.locale, token.user.effective_locale)
        }
    }

    func testAuthChallenge() {
        var disposition: URLSession.AuthChallengeDisposition?
        var credential: URLCredential?
        controller.view.layoutIfNeeded()
        controller.webView(controller.webView, didReceive: .make(authenticationMethod: NSURLAuthenticationMethodHTTPBasic)) {
            disposition = $0
            credential = $1
        }
        let alert = router.presented as? UIAlertController
        XCTAssertEqual(alert?.title, "Login")
        XCTAssertEqual(alert?.textFields?.count, 2)
        alert?.textFields?.first?.text = "user1"
        alert?.textFields?.last?.text = "password123"
        let submit = alert?.actions.first { $0.title == "OK" } as? AlertAction
        submit?.handler?(submit!)
        XCTAssertEqual(disposition, .useCredential)
        XCTAssertEqual(credential?.user, "user1")
        XCTAssertEqual(credential?.password, "password123")
    }

    func testAuthChallengeCancel() {
        controller.view.layoutIfNeeded()
        var disposition: URLSession.AuthChallengeDisposition?
        var credential: URLCredential?
        controller.webView(controller.webView, didReceive: .make(authenticationMethod: NSURLAuthenticationMethodHTTPBasic)) {
            disposition = $0
            credential = $1
        }
        let alert = router.presented as? UIAlertController
        XCTAssertEqual(alert?.title, "Login")
        let cancel = alert?.actions.first { $0.title == "Cancel" } as? AlertAction
        cancel?.handler?(cancel!)
        XCTAssertEqual(disposition, .performDefaultHandling)
        XCTAssertNil(credential)
    }

    func testAuthChallengeUnsupported() {
        var disposition: URLSession.AuthChallengeDisposition?
        var credential: URLCredential?
        controller.webView(controller.webView, didReceive: .make(authenticationMethod: NSURLAuthenticationMethodServerTrust)) {
            disposition = $0
            credential = $1
        }
        XCTAssertEqual(disposition, .performDefaultHandling)
        XCTAssertNil(credential)
    }

    func testOpenTab() {
        controller.view.layoutIfNeeded()
        let mockAction = MockAction()
        mockAction.mockRequest = URLRequest(url: URL(string: "data:text/plain,")!)
        XCTAssertNil(controller.webView(controller.webView, createWebViewWith: WKWebViewConfiguration(), for: mockAction, windowFeatures: WKWindowFeatures()))
        XCTAssertEqual(controller.webView.url, URL(string: "data:text/plain,"))
    }

    class MockAction: WKNavigationAction {
        var mockRequest: URLRequest!
        override var request: URLRequest { return mockRequest }
    }
}

extension LoginWebViewControllerTests: LoginDelegate {
    func openExternalURL(_ url: URL) {
        opened = url
    }

    func userDidLogin(session: LoginSession) {
        loggedIn = session
    }

    func userDidLogout(session: LoginSession) {}
}
