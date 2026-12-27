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

import Combine
import CombineExt
@testable import Core
import PhotosUI
import SwiftUI
import TestsFoundation
import UniformTypeIdentifiers
import XCTest

final class UnsentPagesTests: CoreTestCase {

    private final class Page: UIViewController, KeepsUnsentWork {
        var keepsUnsentWork = true
        var closeCount = 0

        func willCloseForAnotherUser() { closeCount += 1 }
    }

    private var root: UIViewController!

    override func setUp() {
        super.setUp()
        UnsentRecording.forgetAll()
        root = UIViewController()
        window.rootViewController = root
    }

    override func tearDown() {
        root = nil
        super.tearDown()
    }

    func test_loss_shouldBeUnknownForAPageThatDoesNotKeepItsWork() {
        // WHEN there is no page on top
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)

        // WHEN the page keeps the work
        let page = Page()
        root.present(UINavigationController(rootViewController: page), animated: false)
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)

        // WHEN something is not saved yet
        page.keepsUnsentWork = false
        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)
    }

    func test_loss_whenAnotherPageIsOnTop_shouldLookAtBoth() {
        let page = Page()
        root.present(page, animated: false)
        // UIKit drops a second page that comes before the first one is there.
        waitUntil(5, shouldFail: true) { page.viewIfLoaded?.window != nil && !page.isBeingPresented }
        page.present(UIViewController(), animated: false)
        waitUntil(5, shouldFail: true) { page.presentedViewController != nil }

        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)
    }

    func test_loss_whenARecordingIsNotSent_shouldNameItOnlyIfNothingElseIsLost() {
        let page = Page()
        let recorder = UIViewController()
        root.present(page, animated: false)
        page.present(recorder, animated: false)
        var recording: UnsentRecording? = .init(page: recorder) {}
        XCTAssertNotNil(recording)

        // WHEN the page under the recorder keeps its work
        XCTAssertEqual(UnsentPages.loss(env: environment), .recording)

        // WHEN it does not
        page.keepsUnsentWork = false
        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)

        // WHEN the recorder is a part of the first page
        root.dismiss(animated: false)
        waitUntil(5, shouldFail: true) { root.presentedViewController == nil }
        XCTAssertEqual(UnsentPages.loss(env: environment), .recording)

        // WHEN it is sent
        recording = nil
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)
    }

    func test_loss_whenSomethingInTheMemoryIsNotSent_shouldBeUnknown() {
        let kept = KeptObject()
        environment.keptForPerson["some name"] = kept
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)

        // WHEN
        kept.hasUnsentWork = true
        // THEN
        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)

        // WHEN only a tab opens, so that the person stays
        var openCount = 0
        UnsentPages.askBeforeOpeningTab(closing: [], env: environment) { openCount += 1 }
        // THEN
        XCTAssertEqual(openCount, 1)
        XCTAssertNil(router.presented)
    }

    func test_willCloseForAnotherUser_shouldStopTheRecordingAndTellThePages() {
        let page = Page()
        root.present(UINavigationController(rootViewController: page), animated: false)
        var stopCount = 0
        let recording = UnsentRecording(page: nil) { stopCount += 1 }

        withExtendedLifetime(recording) {
            UnsentPages.willCloseForAnotherUser(env: environment)
        }

        XCTAssertEqual(stopCount, 1)
        XCTAssertEqual(page.closeCount, 1)
    }

    // MARK: - Pages above a draft

    func test_loss_whenReceiversAreChosenAboveAMessage_shouldLookOnlyAtTheMessage() {
        let message = Page()
        root.present(message, animated: false)
        waitUntil(5, shouldFail: true) { message.viewIfLoaded?.window != nil && !message.isBeingPresented }
        message.present(UINavigationController(rootViewController: makeReceiversPage()), animated: false)
        waitUntil(5, shouldFail: true) { message.presentedViewController != nil }

        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)

        // WHEN the message is not saved
        message.keepsUnsentWork = false
        // THEN
        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)
    }

    func test_losesNothing_whenAPageOnlyOffersAChoice_shouldBeTrue() {
        let people = AddressBookAssembly.makeAddressbookRecipientViewController(
            recipientContext: .init(name: "some name", context: .course("42")),
            roleName: "some role",
            recipients: [],
            canSelectAllRecipient: false,
            recipientDidSelect: .init(),
            selectedRecipients: .init([]),
            env: environment
        )
        let courses = InboxCoursePickerAssembly.makeInboxCoursePickerViewController(env: environment, selected: nil) { _ in }
        let canvasFiles = CoreHostingController(
            AttachmentPickerAssembly.makeCanvasFilePicker(router: router) { _ in },
            env: environment
        )

        let pages: [UIViewController] = [
            makeReceiversPage(),
            people,
            courses,
            canvasFiles,
            BottomSheetPickerViewController.create(),
            UIDocumentPickerViewController(forOpeningContentTypes: [.item]),
            PHPickerViewController(configuration: .init()),
            UIImagePickerController()
        ]

        XCTAssertEqual(pages.filter { !UnsentPages.losesNothing($0) }, [])
    }

    func test_losesNothing_whenPageIsTheCamera_shouldBeFalse() {
        XCTAssertEqual(UnsentPages.losesNothing(Camera()), false)
    }

    func test_loss_whenASheetSaysNothing_shouldBeUnknown() {
        open(Color.clear.sheet(isPresented: .constant(true)) { Text(verbatim: "some text") })

        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)
    }

    func test_loss_whenASheetLosesNothing_shouldBeNothing() {
        open(Color.clear.sheet(isPresented: .constant(true)) { Text(verbatim: "some text").losesNothingWhenClosed() })

        waitUntil(5) { UnsentPages.loss(env: environment) == .nothing }
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)
    }

    func test_loss_whenAFileOfThePhoneIsChosen_shouldBeNothingOnlyAboveASavedPage() {
        let picker = Color.clear.fileImporter(isPresented: .constant(true), allowedContentTypes: [.item]) { _ in }

        // WHEN it lies over a page that keeps its work
        let page = SavedPage(rootView: picker)
        root.present(page, animated: false)
        // Not until the page of the system has drawn itself: that belongs to another process, and the app does not ask for it.
        waitUntil(5, shouldFail: true) { page.presentedViewController != nil }
        // THEN
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)
    }

    func test_loss_whenAPickerLiesOverATab_shouldBeUnknown() {
        // The person can have written something in a web page of the tab, and nobody asks that one.
        let pickers: [UIViewController] = [
            UIDocumentPickerViewController(forOpeningContentTypes: [.item]),
            PHPickerViewController(configuration: .init()),
            UIImagePickerController()
        ]
        for picker in pickers {
            root = UIViewController()
            window.rootViewController = root
            root.present(picker, animated: false)
            waitUntil(5, shouldFail: true) { root.presentedViewController != nil }

            XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)
        }
    }

    // MARK: - Discussion in a tab

    func test_addDiscussions_shouldNameTheAnswerOnlyIfThereIsOne() {
        let inATab = DiscussionPageStub.make(env: environment)
        let behindAnotherPage = DiscussionPageStub.make(env: environment)
        let tabs = UITabBarController()
        let secondTab = UINavigationController(rootViewController: behindAnotherPage.page)
        secondTab.pushViewController(UIViewController(), animated: false)
        tabs.viewControllers = [UIViewController(), UINavigationController(rootViewController: inATab.page), secondTab]
        window.rootViewController = tabs

        // WHEN the person only reads
        XCTAssertEqual(lossWithDiscussions(.nothing), .nothing)
        XCTAssertEqual(lossWithDiscussions(.recording), .recording)

        // WHEN there is an answer
        behindAnotherPage.webView.answer = true
        XCTAssertEqual(lossWithDiscussions(.nothing), .discussion)
        // Two things are lost, and the general words fit to both.
        XCTAssertEqual(lossWithDiscussions(.recording), .unknown)

        // WHEN one page does not answer
        inATab.webView.answer = nil
        behindAnotherPage.webView.answer = false
        XCTAssertEqual(lossWithDiscussions(.nothing), .unknown)
    }

    func test_addDiscussions_whenThereIsNoDiscussion_shouldChangeNothing() {
        let losses: [UnsentPages.Loss] = [.nothing, .recording, .unknown]

        XCTAssertEqual(losses.map(lossWithDiscussions), losses)
    }

    // MARK: - Link to a tab

    func test_askBeforeOpeningTab_shouldAskOnlyIfSomethingIsLost() throws {
        let discussion = DiscussionPageStub.make(env: environment)
        discussion.webView.answer = true
        let closing = UINavigationController(rootViewController: discussion.page)
        let staying = UIViewController()
        let tabs = UITabBarController()
        tabs.viewControllers = [staying, closing]
        window.rootViewController = tabs
        var openCount = 0

        // WHEN the answer is in a tab that stays as it is
        UnsentPages.askBeforeOpeningTab(closing: [staying], env: environment) { openCount += 1 }
        // THEN
        XCTAssertEqual(openCount, 1)
        XCTAssertNil(router.presented)

        // WHEN it is in the tab that opens
        UnsentPages.askBeforeOpeningTab(closing: [closing], env: environment) { openCount += 1 }
        // THEN
        XCTAssertEqual(openCount, 1)
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, "Your answer in the discussion is not sent. It is lost if you leave.")
        XCTAssertEqual(alert.actions.map(\.title), ["Cancel", "Leave"])

        // WHEN
        (alert.actions.last as? AlertAction)?.handler?(AlertAction())
        // THEN
        XCTAssertEqual(openCount, 2)
    }

    func test_askBeforeOpeningTab_whenADiscussionLiesOverTheTabs_shouldAskThatPageToo() {
        let discussion = DiscussionPageStub.make(env: environment)
        let root = RootWithPageOnTop()
        root.pageOnTop = discussion.page
        window.rootViewController = root
        var openCount = 0

        // WHEN the person came from a notice and only reads
        UnsentPages.askBeforeOpeningTab(closing: [], env: environment) { openCount += 1 }
        // THEN
        XCTAssertEqual(openCount, 1)
        XCTAssertNil(router.presented)

        // WHEN there is an answer
        discussion.webView.answer = true
        UnsentPages.askBeforeOpeningTab(closing: [], env: environment) { openCount += 1 }
        // THEN
        XCTAssertEqual(openCount, 1)
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "Your answer in the discussion is not sent. It is lost if you leave.")
    }

    func test_askBeforeOpeningTab_whenAFormLiesOverTheTabs_shouldAlwaysAskThePerson() {
        let form = DiscussionPageStub.make(env: environment, isForm: true)
        let root = RootWithPageOnTop()
        root.pageOnTop = form.page
        window.rootViewController = root
        var openCount = 0

        // WHEN the web page does not know of anything, because only a title is written
        form.webView.answer = false
        UnsentPages.askBeforeOpeningTab(closing: [], env: environment) { openCount += 1 }

        // THEN
        XCTAssertEqual(openCount, 0)
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "Anything that you have not sent or saved is lost.")
    }

    func test_askBeforeOpeningTab_whenAnotherLinkComesDuringTheCheck_shouldOpenOnlyTheLastOne() {
        let discussion = DiscussionPageStub.make(env: environment)
        discussion.webView.isSlow = true
        let tab = UINavigationController(rootViewController: discussion.page)
        window.rootViewController = UIViewController()
        var opened: [String] = []

        // WHEN
        for link in ["link 1", "link 2", "link 3"] {
            UnsentPages.askBeforeOpeningTab(closing: [tab], env: environment) { opened.append(link) }
        }
        discussion.webView.giveAnswer()
        // THEN the last one has its own check
        XCTAssertEqual(opened, [])

        // WHEN
        discussion.webView.giveAnswer()
        // THEN
        XCTAssertEqual(opened, ["link 3"])
    }

    // MARK: - Message

    func test_messagePage_shouldKeepItsWork() throws {
        let page = ComposeMessageAssembly.makeComposeMessageViewController(env: environment)

        let testee = try XCTUnwrap(page as? KeepsUnsentWork)

        XCTAssertEqual(testee.keepsUnsentWork, true)
    }

    // MARK: - Private helpers

    private final class KeptObject: HoldsUnsentWork {
        var hasUnsentWork = false
    }

    /// On the screen, the real web page of the discussion would load. So it is only said to be there.
    private final class RootWithPageOnTop: UIViewController {
        var pageOnTop: UIViewController?
        override var presentedViewController: UIViewController? { pageOnTop }
    }

    private final class SavedPage<Content: View>: UIHostingController<Content>, KeepsUnsentWork {
        var keepsUnsentWork: Bool { true }
    }

    /// A simulator has no camera, and a real picker then stops the app.
    private final class Camera: UIImagePickerController {
        override var sourceType: SourceType {
            get { .camera }
            set {}
        }
    }

    /// Nil if the answer does not come at once.
    private func lossWithDiscussions(_ loss: UnsentPages.Loss) -> UnsentPages.Loss? {
        var result: UnsentPages.Loss?
        UnsentPages.addDiscussions(to: loss, env: environment) { result = $0 }
        return result
    }

    private func makeReceiversPage() -> UIViewController {
        AddressBookAssembly.makeAddressbookRoleViewController(
            recipientContext: .init(name: "some name", context: .course("42")),
            teacherOnly: false,
            canChooseGroups: false,
            didSelectRecipient: .init(),
            selectedRecipients: .init([]),
            env: environment
        )
    }

    /// Waits until the page on top of this one is there.
    private func open<Content: View>(_ content: Content) {
        let page = UIHostingController(rootView: content)
        window.rootViewController = page
        waitUntil(5, shouldFail: true) { page.presentedViewController?.viewIfLoaded?.window != nil }
    }
}
