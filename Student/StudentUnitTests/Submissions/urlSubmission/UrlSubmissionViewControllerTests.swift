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
@testable import Student
import TestsFoundation
import XCTest

final class UrlSubmissionViewControllerTests: StudentTestCase {

    /// The storyboard has no word, so this one comes from the texts that are translated.
    func test_previewLabel_shouldHaveItsWord() {
        let testee = UrlSubmissionViewController.create(env: env, courseID: "1", assignmentID: "2", userID: "3")

        testee.loadViewIfNeeded()

        XCTAssertEqual(testee.previewLabel.text, "Preview")
    }

    func test_preview_shouldHaveTheStoreOfThePerson() {
        let testee = UrlSubmissionViewController.create(env: env, courseID: "1", assignmentID: "2", userID: "3")

        testee.loadViewIfNeeded()

        XCTAssertEqual(testee.webView.superview, testee.webViewPlace)
        XCTAssertEqual(testee.webView.configuration.websiteDataStore, WebStore.current)
    }

    func test_buttons_shouldMakeOnlyTheOneThatHandsInStrong() {
        let testee = UrlSubmissionViewController.create(env: env, courseID: "1", assignmentID: "2", userID: "3")

        testee.loadViewIfNeeded()

        XCTAssertEqual(testee.navigationItem.rightBarButtonItem?.title, "Submit")
        XCTAssertEqual(testee.navigationItem.rightBarButtonItem?.style, .done)
        XCTAssertEqual(testee.navigationItem.leftBarButtonItem?.title, "Cancel")
        XCTAssertEqual(testee.navigationItem.leftBarButtonItem?.style, .plain)
    }

    func test_dismiss_shouldCloseAndSayOnThePageBelowThatItIsHandedIn() {
        let testee = UrlSubmissionViewController.create(env: env, courseID: "1", assignmentID: "2", userID: "3")
        let pageBelow = UIViewController()
        let window = UIWindow.inTestScene()
        window.rootViewController = pageBelow
        window.isHidden = false
        pageBelow.present(UINavigationController(rootViewController: testee), animated: false)
        waitUntil(5, shouldFail: true) { testee.view.window != nil }
        XCTAssertEqual(pageBelow.snackBarOnScreen().visibleSnack, nil)

        testee.dismiss()

        waitUntil(5, shouldFail: true) { pageBelow.snackBarOnScreen().visibleSnack != nil }
        XCTAssertEqual(pageBelow.snackBarOnScreen().visibleSnack, "Your assignment is handed in.")
        XCTAssertEqual(pageBelow.presentedViewController, nil)
        window.isHidden = true
    }
}
