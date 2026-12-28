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

final class WebStoreTests: CoreTestCase {

    private static let testData = (
        school: URL(string: "https://school.test")!,
        person1: LoginSession.make(baseURL: URL(string: "https://school.test")!, userID: "some id 1"),
        person2: LoginSession.make(baseURL: URL(string: "https://school.test")!, userID: "some id 2")
    )
    private lazy var testData = Self.testData

    override func tearDown() {
        WebStore.remove(of: testData.person1)
        WebStore.remove(of: testData.person2)
        super.tearDown()
    }

    // MARK: - Person

    func test_store_shouldBelongToOnePerson() {
        let env = AppEnvironment()

        env.userDidLogin(session: testData.person1)
        let first = WebStore.current
        XCTAssertEqual(first.isPersistent, true)
        XCTAssertEqual(WKWebViewConfiguration.defaultConfiguration.websiteDataStore, first)

        // WHEN the same person logs in again
        env.userDidLogin(session: .make(accessToken: "new token", baseURL: testData.school, userID: testData.person1.userID))
        // THEN
        XCTAssertEqual(WebStore.current, first)

        // WHEN another account works in the background
        env.userDidLogin(session: testData.person2, isSilent: true)
        // THEN
        XCTAssertEqual(WebStore.current, first)

        // WHEN another person has the screen
        env.userDidLogin(session: testData.person2)
        // THEN
        XCTAssertEqual(WebStore.current.isPersistent, true)
        XCTAssertNotEqual(WebStore.current.identifier, first.identifier)

        // WHEN the first one is back
        env.userDidLogin(session: testData.person1)
        // THEN
        XCTAssertEqual(WebStore.current.identifier, first.identifier)
    }

    func test_store_whenNobodyIsOnTheScreen_shouldEndWithTheApp() {
        let env = AppEnvironment()

        env.userDidLogin(session: testData.person1)
        WebStore.close()
        XCTAssertEqual(WebStore.current.isPersistent, false)

        env.userDidLogin(session: testData.person1)
        env.userDidLogout(session: testData.person1)
        XCTAssertEqual(WebStore.current.isPersistent, false)
    }

    func test_store_inTheViewOfAnotherPerson_shouldEndWithTheApp() {
        WebStore.open(for: .make(baseURL: testData.school, masquerader: testData.school.appendingPathComponent("users/7"), userID: "some id 1"))

        XCTAssertEqual(WebStore.current.isPersistent, false)
    }

    func test_store_whenAWidgetFindsNoLogin_shouldStay() {
        let env = AppEnvironment()
        env.userDidLogin(session: testData.person1)
        let store = WebStore.current

        env.widgetUserDidLogout()

        XCTAssertEqual(WebStore.current, store)
    }

    func test_identifier_shouldBeTheSameOnlyForTheSameLogin() {
        let identifier = WebStore.identifier(of: testData.person1)

        XCTAssertEqual(WebStore.identifier(of: .make(accessToken: "new token", baseURL: testData.school, userID: "some id 1")), identifier)
        XCTAssertNotEqual(WebStore.identifier(of: testData.person2), identifier)
        XCTAssertNotEqual(WebStore.identifier(of: .make(baseURL: URL(string: "https://school.test:8443")!, userID: "some id 1")), identifier)
    }

    func test_webViews_shouldHaveTheStoreOfThePersonHoweverTheyAreMade() {
        WebStore.open(for: testData.person1)

        for webView in [CoreWebView(), CoreWebView(frame: .zero), CoreWebView(features: []), RichContentEditorViewController.create(
            env: environment, context: .course("7"), uploadTo: .myFiles
        ).webView] {
            XCTAssertEqual(webView.configuration.websiteDataStore, WebStore.current)
        }

        // WHEN somebody has chosen another store
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // THEN
        let webView = CoreWebView(frame: .zero, configuration: configuration)
        XCTAssertEqual(webView.configuration.websiteDataStore, configuration.websiteDataStore)
    }

    // MARK: - Unused stores

    func test_unused_whenNobodyCanReadTheLogins_shouldBeNone() {
        XCTAssertEqual(WebStore.unused([Foundation.UUID()], savedSessions: nil), [])
    }

    func test_unused_shouldNotHaveASavedLoginOrTheOpenStore() {
        let old = Foundation.UUID()
        let saved = WebStore.identifier(of: testData.person1)
        let open = WebStore.identifier(of: testData.person2)
        WebStore.open(for: testData.person2)

        XCTAssertEqual(WebStore.unused([old, saved, open], savedSessions: [testData.person1]), [old])

        // WHEN nobody is logged in any more
        WebStore.close()
        // THEN
        XCTAssertEqual(WebStore.unused([old, saved, open], savedSessions: []), [old, saved, open])
    }

    // MARK: - Logout

    func test_logout_shouldTakeAwayOnlyTheDraftsOfThisPerson() {
        let env = AppEnvironment()
        env.userDidLogin(session: testData.person2)
        let other = openPage()
        env.userDidLogin(session: testData.person1)
        let page = openPage()
        XCTAssertEqual(draft(in: page), "some draft")

        env.userDidLogout(session: testData.person1)

        waitUntil(30, shouldFail: true) { draft(in: page) == nil }
        XCTAssertEqual(draft(in: other), "some draft")
    }

    func test_logout_whenThePersonIsBackBeforeTheRemovalFails_shouldNotEmptyTheStore() {
        let store = WebStore.identifier(of: testData.person1)

        XCTAssertEqual(WebStore.mustEmpty(store, isRemoved: true), false)
        XCTAssertEqual(WebStore.mustEmpty(store, isRemoved: false), true)

        WebStore.open(for: testData.person1)
        XCTAssertEqual(WebStore.mustEmpty(store, isRemoved: false), false)
    }

    // MARK: - Private helpers

    /// A page of the school in which the editor has kept a draft.
    private func openPage() -> WKWebView {
        let page = WKWebView(frame: .zero, configuration: .defaultConfiguration)
        page.loadHTMLString("", baseURL: testData.school)
        waitUntil(30, shouldFail: true) { !page.isLoading }
        _ = result(of: "localStorage.setItem('draft', 'some draft'); true", in: page)
        return page
    }

    private func draft(in page: WKWebView) -> String? { result(of: "localStorage.getItem('draft')", in: page) as? String }

    private func result(of script: String, in page: WKWebView) -> Any? {
        var result: Any?
        let answered = expectation(description: "answered")
        page.evaluateJavaScript(script) { value, _ in
            result = value
            answered.fulfill()
        }
        wait(for: [answered], timeout: 30)
        return result
    }
}
