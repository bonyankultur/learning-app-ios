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
        app = XCUIApplication()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    func test_manualLogin_shouldOpenDashboard() throws {
        try launchWithManagedHost()
        chooseManualOAuth()
        try enterAppKey()
        try logInOnWebPage()

        XCTAssertEqual(app.buttons["TabBar.dashboardTab"].waitForExistence(timeout: 120), true, "No dashboard after login")
        wait(seconds: 15)
        keepPicture("1-dashboard")

        openCourse(named: "Klass 6", picture: "2-class")
        openCourse(named: "Kurs 1", picture: "3-course")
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

    private func chooseManualOAuth() {
        let loginButton = app.buttons["LoginStart.lastLoginButton"]
        XCTAssertEqual(loginButton.waitForExistence(timeout: 90), true, "No login button")
        wait(seconds: 3)

        let methodLabel = app.staticTexts["LoginStart.authenticationMethodLabel"]
        // Each double tap with two fingers goes one step: Canvas, Site Admin, Manual OAuth.
        for _ in 1...3 {
            app.windows.firstMatch.tap(withNumberOfTaps: 2, numberOfTouches: 2)
            wait(seconds: 2)
        }
        XCTAssertEqual(methodLabel.label.contains("OAuth"), true, "Manual login is not selected")
        loginButton.tap()
    }

    private func enterAppKey() throws {
        let idField = app.textFields.element(boundBy: 0)
        XCTAssertEqual(idField.waitForExistence(timeout: 30), true, "No key fields")
        idField.tap()
        idField.typeText(try environmentValue("TEST_APP_KEY_ID"))

        let secretField = app.textFields.element(boundBy: 1)
        secretField.tap()
        secretField.typeText(try environmentValue("TEST_APP_KEY_SECRET"))
        button(in: app.buttons, labels: ["Continue", "Fortsätt"]).tap()
    }

    private func logInOnWebPage() throws {
        let page = app.webViews.firstMatch
        let nameField = page.textFields.firstMatch
        XCTAssertEqual(nameField.waitForExistence(timeout: 120), true, "No web login page")
        nameField.tap()
        nameField.typeText(try environmentValue("TEST_USERNAME"))

        let passwordField = page.secureTextFields.firstMatch
        passwordField.tap()
        passwordField.typeText(try environmentValue("TEST_PASSWORD") + "\n")

        let allowButton = button(in: page.buttons, labels: ["Godkänn", "Authorize"])
        for _ in 1...60 where !allowButton.exists {
            dismissSystemPrompt()
            wait(seconds: 1)
        }
        XCTAssertEqual(allowButton.exists, true, "No allow page")
        allowButton.tap()
    }

    /// iOS can offer to save the password, on top of the app.
    private func dismissSystemPrompt() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Inte nu", "Not Now"] {
            for owner in [springboard, app!] where owner.buttons[label].exists {
                owner.buttons[label].tap()
            }
        }
    }

    private func openCourse(named name: String, picture: String) {
        let card = app.buttons.matching(identifier: "Dashboard.CourseCard.cardButton")
            .matching(NSPredicate(format: "label CONTAINS %@", name))
            .firstMatch
        XCTAssertEqual(card.waitForExistence(timeout: 30), true, "No course card")
        card.tap()
        wait(seconds: 12)
        keepPicture(picture)

        app.buttons["TabBar.dashboardTab"].tap()
        if !card.waitForExistence(timeout: 5) {
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    private func button(in query: XCUIElementQuery, labels: [String]) -> XCUIElement {
        query.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    }

    private func keepPicture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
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
