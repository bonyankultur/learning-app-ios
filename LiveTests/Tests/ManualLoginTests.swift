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

/// Logs in to a self-hosted test server through the app's own screens.
///
/// The normal login asks Instructure for the server's app key, and only their customers are listed there. The
/// app's hidden "Manual OAuth Login" takes the key by hand instead, so it works with any Canvas server.
///
/// The server's address, the key and the login come from the environment. The result bundle holds everything
/// that the test types, so it must never be published unencrypted.
final class ManualLoginTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication(bundleIdentifier: "com.instructure.icanvas")
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    func test_manualLogin_shouldOpenDashboard() throws {
        try launchWithManagedHost()
        // A second try starts logged in, if the first one failed after the login.
        if waitForLoginButton() {
            chooseManualOAuth()
            try enterAppKey()
            try logInOnWebPage()
        }

        XCTAssertEqual(app.buttons["TabBar.dashboardTab"].waitForExistence(timeout: 120), true, "No dashboard after login")
        // From here on, each missing part is reported, and the other pictures are still taken.
        continueAfterFailure = true
        for _ in 1...10 where !answerNotificationQuestion() {
            wait(seconds: 2)
        }
        wait(seconds: 5)
        keepPicture("1-dashboard")

        open("Dashboard.HomeroomCard.homeroomButton", named: "Klass 6", picture: "2-class")
        open("HomeroomDetails.courseButton", named: "Kurs 1", picture: "3-course")
        app.buttons["TabBar.dashboardTab"].tap()
        wait(seconds: 3)
        if !app.buttons["Dashboard.HomeroomCard.homeroomButton"].firstMatch.exists {
            app.buttons["TabBar.dashboardTab"].tap()
        }
        open("Dashboard.HomeroomCard.courseButton", named: "Kurs 2", picture: "4-course-from-card")
    }

    // MARK: - Private helpers

    /// Gives the address in the way a device manager does. The app's school search would send it to Instructure.
    private func launchWithManagedHost() throws {
        let host = try environmentValue("TEST_SERVER_HOST")
        app.launchArguments += [
            "-com.apple.configuration.managed",
            "<dict><key>enableLogin</key><true/><key>host</key><string>\(host)</string></dict>",
            "-AppleLanguages", "(sv)",
            "-AppleLocale", "sv_SE"
        ]
        app.launch()
    }

    /// Returns false when the dashboard opens instead, because someone is logged in already.
    private func waitForLoginButton() -> Bool {
        let loginButton = app.buttons["LoginStart.lastLoginButton"]
        for _ in 1...90 where !loginButton.exists {
            if app.buttons["TabBar.dashboardTab"].exists { return false }
            wait(seconds: 1)
        }
        XCTAssertEqual(loginButton.exists, true, "No login button")
        wait(seconds: 3)
        return true
    }

    private func chooseManualOAuth() {
        let methodLabel = app.staticTexts["LoginStart.authenticationMethodLabel"]
        // Each double tap with two fingers goes one step: Canvas, Site Admin, Manual OAuth.
        for _ in 1...3 {
            app.buttons["LoginStart.lastLoginButton"].waitForHittable()
            app.windows.firstMatch.tap(withNumberOfTaps: 2, numberOfTouches: 2)
            wait(seconds: 2)
        }
        XCTAssertEqual(methodLabel.label.contains("OAuth"), true, "Manual login is not selected")
        app.buttons["LoginStart.lastLoginButton"].tap()
    }

    private func enterAppKey() throws {
        let idField = app.textFields.element(boundBy: 0)
        XCTAssertEqual(idField.waitForExistence(timeout: 30), true, "No key fields")
        enter(try environmentValue("TEST_APP_KEY_ID"), into: idField)

        enter(try environmentValue("TEST_APP_KEY_SECRET"), into: app.textFields.element(boundBy: 1))
        button(in: app.buttons, labels: ["Continue", "Fortsätt"]).tap()
    }

    private func logInOnWebPage() throws {
        for _ in 1...8 where !dismissSystemPrompt() {
            wait(seconds: 1)
        }
        let page = app.webViews.firstMatch
        let nameField = page.textFields.firstMatch
        XCTAssertEqual(nameField.waitForExistence(timeout: 120), true, "No web login page")
        enter(try environmentValue("TEST_USERNAME"), into: nameField)

        let password = try environmentValue("TEST_PASSWORD")
        let passwordField = page.secureTextFields.firstMatch

        // iOS can ask to save the password when the form is sent, and then the form is not sent. The login
        // button is still there in that case, so it is pressed again.
        let logInButton = button(in: page.buttons, labels: ["Logga in", "Log In"])
        let allowButton = button(in: page.buttons, labels: ["Godkänn", "Authorize"])
        // A server that trusts the app, or that uses a shared login, shows no allow page.
        let dashboardTab = app.buttons["TabBar.dashboardTab"]
        for _ in 1...8 where !allowButton.exists && !dashboardTab.exists {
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
            for _ in 1...10 where !allowButton.exists && !dashboardTab.exists && !dismissSystemPrompt() {
                wait(seconds: 1)
            }
            wait(seconds: 3)
        }
        XCTAssertEqual(allowButton.exists || dashboardTab.exists, true, "No allow page and no dashboard")
        // On a slow Mac, a press can come before the page listens to it.
        for _ in 1...6 where allowButton.exists {
            allowButton.tap()
            wait(seconds: 10)
        }
    }

    /// On a slow Mac, a tap can come before the page listens to it. So it is repeated until the field has the focus.
    private func enter(_ text: String, into field: XCUIElement) {
        for _ in 1...6 {
            // iOS can lay its password question over the page at any time, also for the app key of the page before.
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

    private func open(_ identifier: String, named name: String, picture: String) {
        let target = app.buttons.matching(identifier: identifier)
            .matching(NSPredicate(format: "label CONTAINS %@", name))
            .firstMatch
        guard target.waitForExistence(timeout: 40) else {
            keepPicture(picture + "-missing")
            return XCTFail("\(identifier) is missing")
        }
        target.tap()
        wait(seconds: 12)
        keepPicture(picture)
    }

    private func button(in query: XCUIElementQuery, labels: [String]) -> XCUIElement {
        query.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    }

    private func keepPicture(_ name: String) {
        let attachment = XCTAttachment(data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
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

private extension XCUIElement {

    func waitForHittable(seconds: Int = 30) {
        for _ in 1...seconds where !isHittable {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
        }
    }
}
