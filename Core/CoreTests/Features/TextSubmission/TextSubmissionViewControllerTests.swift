//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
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
@testable import Core
import TestsFoundation

class TextSubmissionViewControllerTests: CoreTestCase {
    var controller: TextSubmissionViewController!
    var navigation: UINavigationController!

    let request = CreateSubmissionRequest(context: .course("1"), assignmentID: "1", body: .init(submission: .init(
        group_comment: nil,
        submission_type: .online_text_entry,
        body: "<b>submission</b>"
    )))

    class MockEditor: RichContentEditorViewController {
        var currentHTML = "<b>submission</b>"
        var openedHTML: String?
        var loadAgainCount = 0

        override func getHTML(_ callback: @escaping (String) -> Void) {
            callback(currentHTML)
        }

        override func setHTML(_ html: String) {
            openedHTML = html
        }

        override func loadAgain() {
            loadAgainCount += 1
        }

        /// As the web page says it after a change.
        func say(isEmpty: Bool) {
            updateState(["isEmpty": isEmpty, "isUploading": false])
        }
    }

    private var editor: MockEditor { controller.editor as! MockEditor }
    private let place = TextDraftStore.Place(kind: .handIn, assignmentID: "1", userID: "1")
    private var drafts: TextDraftStore {
        let root = workingDirectory.appendingPathComponent("TextSubmissionViewControllerTests", isDirectory: true)
        return TextDraftStore(folder: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
    }
    private var draft: String? { drafts.text(at: place, of: currentSession) }

    override func setUp() {
        super.setUp()
        environment.app = .student
        openPage()
    }

    private func openPage() {
        controller = TextSubmissionViewController
            .create(env: environment, courseID: "1", assignmentID: "1", userID: "1")
        controller.editor = MockEditor()
        controller.drafts = drafts
        navigation = UINavigationController(rootViewController: controller)
        controller.view.layoutIfNeeded()
    }

    func testLayout() {
        controller.viewDidAppear(false)
        XCTAssertEqual(controller.view.backgroundColor, .backgroundLightest)
        XCTAssertEqual(controller.title, "Text Entry")
        XCTAssertEqual(navigation.navigationBar.barTintColor, .backgroundLightest)
        XCTAssertNotNil(controller.keyboard)
    }

    func testRCEError() {
        controller.rce(controller.editor, didError: NSError.instructureError("bwoke"))
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "bwoke")
    }

    func testSubmitError() {
        api.mock(request, error: NSError.instructureError("Oops"))
        let submit = controller.navigationItem.rightBarButtonItem!
        _ = submit.target?.perform(submit.action)
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "Oops")
    }

    func testSubmitSuccess() {
        api.mock(request, value: .make())
        controller.rce(controller.editor, canSubmit: true)
        let submit = controller.navigationItem.rightBarButtonItem!
        XCTAssertTrue(submit.isEnabled)
        _ = submit.target?.perform(submit.action)
        XCTAssertNil(router.presented)
    }

    func test_submit_whenTheServerHasSaidYes_shouldCloseAndSayItOnThePageBelow() {
        let pageBelow = UIViewController()
        window.rootViewController = pageBelow
        pageBelow.present(navigation, animated: false)
        waitUntil(5, shouldFail: true) { navigation.view.window != nil }

        // WHEN
        api.mock(request, error: NSError.instructureError("some error"))
        controller.submit()
        drainMainQueue()
        // THEN
        XCTAssertEqual(pageBelow.snackBarOnScreen().visibleSnack, nil)
        XCTAssertEqual(pageBelow.presentedViewController, navigation)

        // WHEN
        api.mock(request, value: .make())
        controller.submit()
        waitUntil(5, shouldFail: true) { pageBelow.snackBarOnScreen().visibleSnack != nil }
        // THEN
        XCTAssertEqual(pageBelow.snackBarOnScreen().visibleSnack, "Your assignment is handed in.")
        XCTAssertEqual(pageBelow.presentedViewController, nil)
    }

    func test_buttons_shouldMakeOnlyTheOneThatHandsInStrong() {
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.title, "Submit")
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.style, .done)
        XCTAssertEqual(controller.navigationItem.leftBarButtonItem?.title, "Cancel")
        XCTAssertEqual(controller.navigationItem.leftBarButtonItem?.style, .plain)
    }

    // MARK: - Draft

    func test_draft_shouldBeSavedWhileThePersonWritesAndBeThereAgain() {
        XCTAssertEqual(editor.openedHTML, nil)
        // The editor has loaded, and nothing is written yet
        controller.rce(editor, canSubmit: false)
        XCTAssertEqual(controller.keepsUnsentWork, true)

        // WHEN
        controller.rce(editor, canSubmit: true)
        // THEN
        XCTAssertEqual(controller.keepsUnsentWork, false)
        waitUntil(5, shouldFail: true) { draft == "<b>submission</b>" }
        XCTAssertEqual(controller.keepsUnsentWork, true)

        // WHEN the app has ended, and the page opens again
        openPage()
        // THEN
        XCTAssertEqual(editor.openedHTML, "<b>submission</b>")

        // WHEN the new editor is still empty, because it loads
        editor.currentHTML = ""
        controller.rce(editor, canSubmit: false)
        controller.viewWillDisappear(false)
        // THEN
        XCTAssertEqual(draft, "<b>submission</b>")
    }

    func test_draft_whenPersonTakesTheTextAway_shouldGo() {
        controller.rce(editor, canSubmit: true)
        controller.viewWillDisappear(false)
        XCTAssertEqual(draft, "<b>submission</b>")

        editor.currentHTML = ""
        editor.say(isEmpty: true)
        controller.viewWillDisappear(false)

        XCTAssertEqual(draft, nil)
    }

    func test_draft_whenTheEditorLoadsAgain_shouldStay() {
        editor.say(isEmpty: false)
        controller.viewWillDisappear(false)
        XCTAssertEqual(draft, "<b>submission</b>")

        // It has not said anything about the text yet
        editor.updateState(nil)
        controller.viewWillDisappear(false)

        XCTAssertEqual(draft, "<b>submission</b>")
    }

    func test_draft_whenEditorDoesNotAnswer_shouldStay() {
        controller.rce(editor, canSubmit: true)
        controller.viewWillDisappear(false)

        editor.currentHTML = ""
        controller.viewWillDisappear(false)

        XCTAssertEqual(draft, "<b>submission</b>")
    }

    func test_draft_shouldStayAfterARefusedHandInAndGoAfterItHasArrived() {
        controller.rce(editor, canSubmit: true)

        // WHEN
        api.mock(request, error: NSError.instructureError("some error"))
        controller.submit()
        // THEN
        XCTAssertEqual(draft, "<b>submission</b>")

        // WHEN
        api.mock(request, value: .make())
        controller.submit()
        waitUntil(5, shouldFail: true) { draft == nil }
        controller.viewWillDisappear(false)
        // THEN
        XCTAssertEqual(draft, nil)
    }

    func test_submit_whenTheEditorDoesNotAnswer_shouldSendNothingAndKeepTheDraft() throws {
        editor.say(isEmpty: false)
        controller.viewWillDisappear(false)
        api.mock(request, value: .make())

        editor.currentHTML = ""
        controller.submit()

        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.title, "The text was not submitted")
        XCTAssertEqual(alert.message, "Check the text and try again.")
        XCTAssertEqual(editor.loadAgainCount, 1)
        XCTAssertEqual(draft, "<b>submission</b>")
        XCTAssertNil(router.dismissed)
    }

    func test_draft_whenPersonHasLoggedOut_shouldNotComeBack() {
        controller.rce(editor, canSubmit: true)

        environment.userDidLogout(session: currentSession)
        LoginSession.remove(currentSession)
        controller.viewWillDisappear(false)

        XCTAssertEqual(draft, nil)
    }

    // MARK: - Cancel

    func test_cancel_whenNothingIsWritten_shouldCloseAtOnce() {
        controller.cancel()

        XCTAssertNil(router.presented)
        XCTAssertEqual(router.dismissed, controller)
    }

    func test_cancel_whenTheEditorHasSaidNothingYet_shouldCloseAndKeepTheDraft() {
        editor.say(isEmpty: false)
        controller.viewWillDisappear(false)
        openPage()

        // WHEN it still loads
        controller.cancel()
        // THEN
        XCTAssertEqual(router.dismissed, controller)
        XCTAssertEqual(draft, "<b>submission</b>")

        // WHEN it has loaded, but not said anything about the text
        editor.updateState(nil)
        controller.cancel()
        // THEN
        XCTAssertEqual(draft, "<b>submission</b>")

        // WHEN the person has taken the text away
        editor.say(isEmpty: true)
        controller.cancel()
        // THEN
        XCTAssertEqual(draft, nil)
    }

    func test_cancel_whenThereIsText_shouldAsk() throws {
        controller.rce(editor, canSubmit: true)

        // WHEN
        controller.cancel()
        // THEN
        XCTAssertNil(router.dismissed)
        let question = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(question.title, "Save this text as a draft?")
        XCTAssertEqual(question.actions.map(\.title), ["Save Draft", "Delete", "Continue Writing"])

        // WHEN
        try tap(0, in: question)
        // THEN
        XCTAssertEqual(router.dismissed, controller)
        XCTAssertEqual(draft, "<b>submission</b>")

        // WHEN
        try tap(1, in: question)
        controller.viewWillDisappear(false)
        // THEN
        XCTAssertEqual(draft, nil)
    }

    private func tap(_ index: Int, in alert: UIAlertController) throws {
        let action = try XCTUnwrap(alert.actions[index] as? AlertAction)
        action.handler?(action)
    }
}
