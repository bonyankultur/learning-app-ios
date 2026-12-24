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

import XCTest

/// Logs in to a self-hosted test server with the app's one login button, and opens the view of the person's role.
///
/// The server's address, the app's key and the login come from the environment. The result bundle holds everything
/// that the test types and shows, so it must never be published unencrypted.
final class SharedLoginTests: XCTestCase {

    private var app: XCUIApplication!
    private var dashboardTab: XCUIElement { app.buttons["TabBar.dashboardTab"] }
    private var parentCoursesTab: XCUIElement { app.buttons["TabBar.coursesTab"] }
    private var isLoggedIn: Bool { dashboardTab.exists || parentCoursesTab.exists }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication(bundleIdentifier: "com.instructure.icanvas")
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    func test_sharedLogin_shouldOpenViewOfRole() throws {
        try launchWithOneSchool()
        // A second try starts logged in, if the first one failed after the login.
        if waitForLoginButton() {
            keepPicture("0-start")
            XCUIDevice.shared.appearance = .dark
            wait(seconds: 3)
            keepPicture("0-start-dark")
            XCUIDevice.shared.appearance = .light
            wait(seconds: 3)
            app.buttons["SchoolStart.logInButton"].tap()
            try logInOnWebPage()
        }

        var hasLoadingPicture = false
        for _ in 1...120 where !isLoggedIn {
            wait(seconds: 1)
            if !hasLoadingPicture, !app.webViews.firstMatch.exists {
                keepPicture("0-loading")
                hasLoadingPicture = true
            }
        }
        XCTAssertEqual(isLoggedIn, true, "No first page after login")
        // From here on, each missing part is reported, and the other pictures are still taken.
        continueAfterFailure = true
        wait(seconds: 12)
        // The app is Swedish on every phone, and it asks nothing before the first page.
        XCTAssertEqual(app.alerts.count, 0, "A message covers the first page")
        XCTAssertEqual(answerNotificationQuestion(), false, "The app asks about notifications without push")
        keepPicture("1-first-page")

        if parentCoursesTab.exists {
            open(app.staticTexts, named: "Quran", picture: "2-course")
        } else {
            open(app.buttons.matching(identifier: "Dashboard.HomeroomCard.homeroomButton"), named: "Senior 6", picture: "2-class")
            open(app.buttons.matching(identifier: "HomeroomDetails.courseButton"), named: "Quran", picture: "3-course")
        }
        keepPicturesOfHomeScreen()
    }

    /// The icon can be on the first or the second page.
    private func keepPicturesOfHomeScreen() {
        XCUIDevice.shared.press(.home)
        wait(seconds: 3)
        keepPicture("9-home-1")
        XCUIApplication(bundleIdentifier: "com.apple.springboard").swipeLeft()
        wait(seconds: 3)
        keepPicture("9-home-2")
    }

    // MARK: - Private helpers

    /// A signed build has the school's address and key inside. A debug build takes them from here.
    private func launchWithOneSchool() throws {
        let host = try environmentValue("TEST_SERVER_HOST")
        let id = try environmentValue("TEST_APP_KEY_ID")
        let secret = try environmentValue("TEST_APP_KEY_SECRET")
        app.launchArguments += [
            "-SchoolLogin",
            "<dict><key>host</key><string>\(host)</string><key>clientID</key><string>\(id)</string>"
                + "<key>clientSecret</key><string>\(secret)</string><key>color</key><string>#0F5C5C</string></dict>"
        ]
        app.launch()
    }

    /// Returns false when the first page opens instead, because someone is logged in already.
    private func waitForLoginButton() -> Bool {
        let loginButton = app.buttons["SchoolStart.logInButton"]
        for _ in 1...90 where !loginButton.exists || !loginButton.isHittable {
            if isLoggedIn { return false }
            wait(seconds: 1)
        }
        XCTAssertEqual(loginButton.exists, true, "No login button")
        wait(seconds: 3)
        return true
    }

    private func logInOnWebPage() throws {
        let page = app.webViews.firstMatch
        let nameField = page.textFields.firstMatch
        XCTAssertEqual(nameField.waitForExistence(timeout: 120), true, "No web login page")
        enter(try environmentValue("TEST_USERNAME"), into: nameField)

        let password = try environmentValue("TEST_PASSWORD")
        let passwordField = page.secureTextFields.firstMatch

        // iOS can ask to save the password when the form is sent, and then the form is not sent. The login
        // button is still there in that case, so it is pressed again.
        let logInButton = button(in: page.buttons, labels: ["Logga in", "Log In", "Sign In"])
        let allowButton = button(in: page.buttons, labels: ["Godkänn", "Authorize"])
        // A server that trusts the app, or that uses a shared login, shows no allow page.
        for _ in 1...8 where !allowButton.exists && !isLoggedIn {
            if passwordField.exists {
                // A filled password field shows one dot for each character.
                if (passwordField.value as? String)?.count != password.count {
                    enter(password, into: passwordField)
                }
                // The keyboard can cover the button, so the keyboard's own key sends the form.
                if hasFocus(passwordField) {
                    passwordField.typeText("\n")
                } else if logInButton.exists {
                    logInButton.tap()
                }
            }
            for _ in 1...10 where !allowButton.exists && !isLoggedIn && !dismissSystemPrompt() {
                wait(seconds: 1)
            }
            wait(seconds: 3)
        }
        XCTAssertEqual(allowButton.exists || isLoggedIn, true, "No allow page and no dashboard")
        // On a slow Mac, a press can come before the page listens to it.
        for _ in 1...6 where allowButton.exists {
            allowButton.tap()
            wait(seconds: 10)
        }
    }

    /// On a slow Mac, a tap can come before the page listens to it. So it is repeated until the field has the focus.
    private func enter(_ text: String, into field: XCUIElement) {
        for _ in 1...6 {
            // iOS can lay its password question over the page at any time.
            dismissSystemPrompt()
            field.tap()
            wait(seconds: 2)
            if hasFocus(field) { break }
        }
        field.typeText(text)
    }

    private func hasFocus(_ field: XCUIElement) -> Bool {
        field.value(forKey: "hasKeyboardFocus") as? Bool == true
    }

    /// Answers "Not Now" when iOS offers to save the password. Returns true when it was asked.
    @discardableResult
    private func dismissSystemPrompt() -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Inte nu", "Not Now"] {
            for owner in [springboard, app!] where owner.buttons[label].exists {
                owner.buttons[label].tap()
                return true
            }
        }
        return false
    }

    /// Refuses notifications, because the question covers the dashboard. Returns true when it was asked.
    private func answerNotificationQuestion() -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let refuse = button(in: springboard.buttons, labels: ["Don’t Allow", "Don't Allow", "Tillåt inte"])
        guard refuse.exists else { return false }
        refuse.tap()
        return true
    }

    private func open(_ query: XCUIElementQuery, named name: String, picture: String) {
        let target = query.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        guard target.waitForExistence(timeout: 40) else {
            keepPicture(picture + "-missing")
            return XCTFail("\(picture) is missing")
        }
        target.tap()
        wait(seconds: 12)
        keepPicture(picture)
    }

    private func button(in query: XCUIElementQuery, labels: [String]) -> XCUIElement {
        query.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    }

    private func keepPicture(_ name: String) {
        let attachment = XCTAttachment(data: XCUIScreen.main.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func wait(seconds: TimeInterval) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }

    private func environmentValue(_ name: String) throws -> String {
        let value = ProcessInfo.processInfo.environment[name] ?? ""
        return try XCTUnwrap(value.isEmpty ? nil : value, "\(name) is missing")
    }
}
