//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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
import WebKit
import QuickLook
@testable import Core
import TestsFoundation

class DiscussionReplyViewControllerTests: CoreTestCase {
    var context = Context(.course, id: "1")
    lazy var controller = DiscussionReplyViewController
        .create(env: environment, context: context, topicID: "1")

    var baseURL: URL { environment.api.baseURL }
    let webView = MockWebView(features: [])
    class MockWebView: CoreWebView {
        var html: String = ""
        open override func loadHTMLString(_ string: String, baseURL: URL? = AppEnvironment.shared.currentSession?.baseURL) -> WKNavigation? {
            html = string
            return nil
        }

        open override func evaluateJavaScript(_ javaScriptString: String, completionHandler: (@MainActor (Any?, (any Error)?) -> Void)? = nil) {
            completionHandler?(nil, nil)
        }
    }

    override func setUp() {
        super.setUp()
        controller.editor.webView = MockWebView(features: [])
        controller.webView = webView
        api.mock(controller.course, value: .make())
        api.mock(GetDiscussionEntry(context: context, topicID: "1", entryID: "1"), value: .make(
            participants: [ .make(id: 2, display_name: "Bob") ],
            unread_entries: [],
            forced_entries: [],
            view: [
                .make(id: 1, user_id: 2, message: """
                <p>Cube rule all the way.</p>
                <p>Oreos are sandwiches.</p>
                """, replies: [])
            ],
            new_entries: []
        ))
        api.mock(controller.group, value: .make())
        api.mock(controller.topic, value: .make(
            allow_rating: true,
            assignment_id: 1,
            author: .make(display_name: "Instructor", pronouns: "she/her"),
            html_url: baseURL.appendingPathComponent("courses/1/discussion_topics/1"),
            id: 1,
            message: "<p>Is the cube rule of food valid? What's your take?</p>",
            permissions: .make(reply: true),
            posted_at: DateComponents(calendar: .current, year: 2020, month: 5, day: 7, hour: 8, minute: 35).date,
            published: true,
            sort_by_rating: true,
            title: "What is a sandwich?"
        ))
    }

    func testLoadErrorOfOldTextShouldOfferToLoadAgain() {
        let request = GetDiscussionEntry(context: context, topicID: "1", entryID: "42")
        api.mock(request, error: NSError.instructureError("some error"))
        controller.editEntryID = "42"
        controller.view.layoutIfNeeded()
        let errorView = controller.view.subviews.first { $0 is LoadErrorView } as? LoadErrorView
        XCTAssertNotNil(errorView)

        // WHEN the next try gives a good answer
        api.mock(request, value: .make(participants: [], unread_entries: [], forced_entries: [], view: [
            .make(id: 42, user_id: 2, message: "some old text", replies: [])
        ], new_entries: []))
        errorView?.didTapRetry()
        // THEN
        XCTAssertEqual(controller.view.subviews.contains { $0 is LoadErrorView }, false)
        XCTAssertEqual(controller.editEntry?.first?.message, "some old text")
    }

    func test_cancel_shouldAskOnlyIfSomethingIsWritten() {
        controller.view.layoutIfNeeded()
        let cancel = controller.navigationItem.leftBarButtonItem!

        // WHEN there is a text
        controller.rce(controller.editor, canSubmit: true)
        _ = cancel.target?.perform(cancel.action)
        // THEN
        XCTAssertEqual((router.presented as? UIAlertController)?.title, "Close without saving?")
        XCTAssertEqual(router.dismissed, nil)

        // WHEN it is empty again
        controller.rce(controller.editor, canSubmit: false)
        _ = cancel.target?.perform(cancel.action)
        // THEN
        XCTAssertEqual(router.dismissed, controller)
    }

    func test_cancel_whenThereIsOnlyAFile_shouldAsk() {
        controller.view.layoutIfNeeded()
        controller.filePicker(didPick: workingDirectory.appendingPathComponent("some_file.txt"))

        controller.cancel()

        XCTAssertEqual((router.presented as? UIAlertController)?.title, "Close without saving?")
        XCTAssertEqual(router.dismissed, nil)
    }

    func test_cancel_whileAPictureIsOnItsWay_shouldAsk() {
        controller.view.layoutIfNeeded()
        controller.rce(controller.editor, canSubmit: false)
        controller.rce(controller.editor, isUploading: true)

        controller.cancel()

        XCTAssertEqual((router.presented as? UIAlertController)?.title, "Close without saving?")
    }

    func test_cancel_whileTheAnswerIsOnItsWay_shouldWait() {
        controller.view.layoutIfNeeded()
        let cancel = controller.navigationItem.leftBarButtonItem

        // WHEN it is on its way
        controller.sendButton.customView = UIView()
        controller.cancel()
        // THEN
        XCTAssertEqual(router.dismissed, nil)
        XCTAssertEqual(router.presented, nil)

        // WHEN it does not arrive
        cancel?.isEnabled = false
        controller.saveReplyComplete(error: NSError.internalError())
        // THEN
        XCTAssertEqual(cancel?.isEnabled, true)
        XCTAssertEqual(router.dismissed, nil)
    }

    func testLayout() {
        let nav = UINavigationController(rootViewController: controller)
        controller.view.layoutIfNeeded()
        controller.viewWillAppear(false)
        XCTAssertEqual(nav.navigationBar.barTintColor, .backgroundLightest)
        XCTAssertEqual(controller.titleSubtitleView.title, "Reply")
        XCTAssertEqual(controller.titleSubtitleView.subtitle, "Course One")
        XCTAssert(webView.html.contains("Is the cube rule of food valid? What's your take?"))

        XCTAssertEqual(controller.viewMoreButton.isHidden, true)
        controller.contentHeight.constant = 500
        XCTAssertEqual(controller.viewMoreButton.isHidden, false)
        XCTAssertEqual(controller.viewMoreButton.title(for: .normal), "View More")
        controller.viewMoreButton.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(controller.viewMoreButton.title(for: .normal), "View Less")

        controller.editor.delegate?.rce(controller.editor, didError: NSError.internalError())
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "Internal Error")
        XCTAssertEqual(controller.sendButton.isEnabled, false)
        controller.editor.delegate?.rce(controller.editor, canSubmit: true)
        XCTAssertEqual(controller.sendButton.isEnabled, true)
        controller.editor.delegate?.rce(controller.editor, canSubmit: false)

        XCTAssertEqual(controller.attachBadge.isHidden, true)
        (controller.attachButton.customView as? UIButton)?.sendActions(for: .primaryActionTriggered)
        XCTAssert(router.presented is BottomSheetPickerViewController)
        XCTAssertNoThrow(controller.filePicker.delegate?.filePicker(didRetry: .make()))
        let attachment = URL(fileURLWithPath: "/attachment.png")
        controller.filePicker.delegate?.filePicker(didPick: attachment)
        XCTAssertEqual(controller.attachBadge.isHidden, false)
        XCTAssertEqual(controller.sendButton.isEnabled, true)
        XCTAssertEqual(controller.attachmentURL, attachment)

        (controller.attachButton.customView as? UIButton)?.sendActions(for: .primaryActionTriggered)
        let sheet = router.presented as? BottomSheetPickerViewController
        XCTAssertEqual(sheet?.actions.count, 2)
        XCTAssertEqual(sheet?.actions.first?.title, "View")
        sheet?.actions.first?.action()
        let preview = router.presented as? QLPreviewController
        XCTAssert(preview?.dataSource === controller)
        XCTAssertEqual(preview?.dataSource?.numberOfPreviewItems(in: preview!), 1)
        XCTAssertNotNil(preview?.dataSource?.previewController(preview!, previewItemAt: 0))

        XCTAssertEqual(sheet?.actions.last?.title, "Delete")
        sheet?.actions.last?.action()
        XCTAssertEqual(controller.attachBadge.isHidden, true)
        XCTAssertEqual(controller.sendButton.isEnabled, false)
        XCTAssertEqual(controller.attachmentURL, nil)
        XCTAssertEqual(preview?.dataSource?.numberOfPreviewItems(in: preview!), 0)

        api.mock(CreateDiscussionReply(context: context, topicID: "1", message: ""), error: NSError.internalError())
        _ = controller.sendButton.target?.perform(controller.sendButton.action)
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "Internal Error")
        XCTAssertEqual(controller.sendButton.customView, nil)
        api.mock(CreateDiscussionReply(context: context, topicID: "1", message: ""), value: .make())
        _ = controller.sendButton.target?.perform(controller.sendButton.action)
    }

    func testReplyTo() {
        controller.webView = CoreWebView() // unlink prev controller
        context = Context(.group, id: "1")
        controller = DiscussionReplyViewController
            .create(env: environment, context: context, topicID: "1", replyToEntryID: "1")
        setUp()
        controller.view.layoutIfNeeded()
        XCTAssertEqual(controller.titleSubtitleView.title, "Reply")
        XCTAssertEqual(controller.titleSubtitleView.subtitle, "Group One")
        XCTAssert(webView.html.contains("Oreos are sandwiches."))
    }

    func testEdit() {
        controller = DiscussionReplyViewController
            .create(env: environment, context: context, topicID: "1", editEntryID: "1")
        setUp()
        controller.view.layoutIfNeeded()
        XCTAssertEqual(controller.titleSubtitleView.title, "Edit")
        XCTAssertEqual(controller.titleSubtitleView.subtitle, "Course One")
        XCTAssert(webView.html.contains("Is the cube rule of food valid? What's your take?"))

        api.mock(UpdateDiscussionReply(context: context, topicID: "1", entryID: "1", message: ""), error: NSError.internalError())
        _ = controller.sendButton.target?.perform(controller.sendButton.action)
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "Internal Error")
        XCTAssertEqual(controller.sendButton.customView, nil)
        api.mock(UpdateDiscussionReply(context: context, topicID: "1", entryID: "1", message: ""), value: .make())
        _ = controller.sendButton.target?.perform(controller.sendButton.action)
    }
}
