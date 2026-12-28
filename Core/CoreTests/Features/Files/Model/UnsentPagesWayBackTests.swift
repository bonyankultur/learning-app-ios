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
import UIKit
import XCTest

/// Each way that takes a discussion away. The real web page is not on the screen here: a stand-in gives its answer.
final class UnsentPagesWayBackTests: CoreTestCase {

    private var page: UIViewController!
    private var webView: DiscussionPageStub.WebView!
    private var first: UIViewController!
    private var navigation: CoreNavigationController!

    override func setUp() {
        super.setUp()
        let discussion = DiscussionPageStub.make(env: environment)
        page = discussion.page
        webView = discussion.webView
        first = .init()
        navigation = .init(rootViewController: first)
        navigation.pushViewController(page, animated: false)
    }

    override func tearDown() {
        page = nil
        webView = nil
        first = nil
        navigation = nil
        super.tearDown()
    }

    // MARK: - Leave

    func test_leave_whenThePersonOnlyReads_shouldAskNothing() {
        var leaveCount = 0
        webView.answer = false

        UnsentPages.askBeforeLeaving(navigation) { leaveCount += 1 }

        XCTAssertEqual(leaveCount, 1)
        XCTAssertEqual(router.presented, nil)
    }

    func test_leave_whenAnAnswerIsWrittenOrThePageSaysNothing_shouldLeaveOnlyWhenThePersonSaysSo() throws {
        for answer in [true, nil] as [Bool?] {
            var leaveCount = 0
            webView.answer = answer
            router.viewControllerCalls = []

            UnsentPages.askBeforeLeaving(page) { leaveCount += 1 }
            XCTAssertEqual(leaveCount, 0)

            try closeWithoutSaving()
            XCTAssertEqual(leaveCount, 1)
        }
    }

    func test_leave_whenTheAnswerIsOnTheScreen_shouldAskWithoutAHint() throws {
        webView.answer = true
        let view = try XCTUnwrap(page.viewIfLoaded)
        window.rootViewController?.view.addSubview(view)

        UnsentPages.askBeforeLeaving(page) {}

        XCTAssertEqual((router.presented as? UIAlertController)?.title, "Close without saving?")
        XCTAssertEqual((router.presented as? UIAlertController)?.message, nil)
        view.removeFromSuperview()
    }

    func test_leave_whenOnlyThePageBelowHasAText_shouldTellThatItIsNotOnTheScreen() throws {
        let open = DiscussionPageStub.make(env: environment)
        let view = try XCTUnwrap(open.page.viewIfLoaded)
        window.rootViewController?.view.addSubview(view)
        navigation.pushViewController(open.page, animated: false)
        webView.answer = true

        UnsentPages.askBeforeLeaving(navigation) {}
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "You have written something that is not sent.")

        // WHEN nobody knows if there is a text
        router.viewControllerCalls = []
        webView.answer = nil
        UnsentPages.askBeforeLeaving(navigation) {}
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "Anything that you have not sent or saved is lost.")

        // WHEN the open page has a text too
        router.viewControllerCalls = []
        open.webView.answer = true
        UnsentPages.askBeforeLeaving(navigation) {}
        XCTAssertEqual((router.presented as? UIAlertController)?.message, nil)
        view.removeFromSuperview()
    }

    func test_leave_whenThereIsNoDiscussion_shouldLeaveAtOnce() {
        var leaveCount = 0

        UnsentPages.askBeforeLeaving(first) { leaveCount += 1 }

        XCTAssertEqual(leaveCount, 1)
    }

    // MARK: - Back

    func test_backButton_shouldBeAskedFromTheMomentThePageAppears() {
        UnsentPages.watchTheWayBack(of: page, env: environment)

        XCTAssertNotNil(page.navigationItem.backAction)
        XCTAssertNil(first.navigationItem.backAction)
    }

    func test_backButton_whenTheDiscussionIsInsideAnotherPage_shouldBeThatOfTheOuterPage() {
        let outer = UIViewController()
        outer.addChild(page)
        navigation.setViewControllers([first, outer], animated: false)

        UnsentPages.watchTheWayBack(of: page, env: environment)

        XCTAssertNotNil(outer.navigationItem.backAction)
    }

    func test_backButton_onTheFirstPageOfTheRightColumn_shouldBeAskedOnlyInANarrowWindow() {
        let column = ColumnNavigation(rootViewController: page)

        // WHEN the window is narrow
        column.outer = navigation
        UnsentPages.updateBackButton(of: page, in: column)
        // THEN
        XCTAssertNotNil(page.navigationItem.backAction)

        // WHEN it is wide again, and the page has no back button
        column.outer = nil
        UnsentPages.updateBackButton(of: page, in: column)
        // THEN
        XCTAssertNil(page.navigationItem.backAction)
    }

    func test_menuOfTheBackButton_shouldBeAwayOnlyWhereItLeadsPastADiscussion() {
        let list = UIViewController()
        let link = UIViewController()
        let hasNoMenu = { (page: UIViewController) in page.navigationItem.backBarButtonItem is BackButtonWithoutMenu }
        navigation.setViewControllers([first, list], animated: false)

        // WHEN the discussion comes on top
        navigation.pushViewController(page, animated: false)
        // THEN its own button, which lies in the page below, has no menu
        XCTAssertEqual([first, list, page].map(hasNoMenu), [false, true, false])

        // WHEN a link is open on top of it
        navigation.pushViewController(link, animated: false)
        // THEN
        XCTAssertEqual([first, list, page, link].map(hasNoMenu), [false, true, true, false])

        // WHEN the discussion is gone
        navigation.setViewControllers([first, list, link], animated: false)
        navigation.updateBackMenus()
        // THEN
        XCTAssertEqual([first, list, link].map(hasNoMenu), [false, false, false])
    }

    /// "Next" pushes nothing. The pages change inside the page of the module, and the page of a discussion tells when it appears.
    func test_menuOfTheBackButton_whenADiscussionAppearsInsideAPage_shouldBeAway() {
        let module = UIViewController()
        let pages = PagesViewController()
        module.addChild(pages)
        navigation.setViewControllers([first, module], animated: false)
        pages.setCurrentPage(UIViewController())
        navigation.updateWaysBack()
        XCTAssertEqual(first.navigationItem.backBarButtonItem is BackButtonWithoutMenu, false)

        pages.setCurrentPage(page, direction: .forward)
        UnsentPages.watchTheWayBack(of: page, env: environment)

        XCTAssertEqual(first.navigationItem.backBarButtonItem is BackButtonWithoutMenu, true)
    }

    func test_backButtonWithoutMenu_shouldNotTakeTheMenuOfTheSystem() {
        let testee = BackButtonWithoutMenu.make()

        testee.menu = UIMenu(children: [UIAction(title: "some page") { _ in }])

        XCTAssertNil(testee.menu)
        XCTAssertEqual(testee.accessibilityLabel, "Back")
    }

    func test_goBack_whenPressedTwiceBeforeThePageAnswers_shouldGoBackOnce() {
        let middle = UIViewController()
        navigation.setViewControllers([first, middle, page], animated: false)
        webView.answer = false
        webView.isSlow = true

        UnsentPages.goBack(from: page)
        UnsentPages.goBack(from: page)
        XCTAssertEqual(navigation.viewControllers, [first, middle, page])

        webView.giveAnswer()
        XCTAssertEqual(navigation.viewControllers, [first, middle])
    }

    func test_goBack_whenAnAnswerIsWritten_shouldAskFirst() throws {
        webView.answer = true

        UnsentPages.goBack(from: page)
        XCTAssertEqual(navigation.viewControllers, [first, page])

        try closeWithoutSaving()
        XCTAssertEqual(navigation.viewControllers, [first])
    }

    func test_voiceOverBack_whenAnAnswerIsWritten_shouldAskFirst() throws {
        webView.answer = true

        XCTAssertEqual(navigation.accessibilityPerformEscape(), true)
        XCTAssertEqual(navigation.viewControllers, [first, page])

        try closeWithoutSaving()
        XCTAssertEqual(navigation.viewControllers, [first])
    }

    func test_swipeBack_whenThePersonOnlyReads_shouldGoBackByItself() {
        webView.answer = false

        XCTAssertEqual(beginsToSwipe, false)

        XCTAssertEqual(navigation.viewControllers, [first])
        XCTAssertEqual(router.presented, nil)
    }

    func test_swipeBack_whenAnAnswerIsWritten_shouldAskFirst() throws {
        webView.answer = true

        XCTAssertEqual(beginsToSwipe, false)
        XCTAssertEqual(navigation.viewControllers, [first, page])

        try closeWithoutSaving()
        XCTAssertEqual(navigation.viewControllers, [first])
    }

    func test_swipeBack_onAnotherPage_shouldBeginAsBefore() {
        navigation.setViewControllers([first, UIViewController()], animated: false)

        XCTAssertEqual(beginsToSwipe, true)
    }

    // MARK: - Sheets

    func test_doneButton_whenAnAnswerIsWritten_shouldAskFirst() throws {
        let sheet = SheetNavigation(rootViewController: page)
        page.addDoneButton(side: .left)
        webView.answer = true

        page.dismissDoneButton()
        XCTAssertEqual(sheet.dismissCount, 0)

        try closeWithoutSaving()
        XCTAssertEqual(sheet.dismissCount, 1)
    }

    func test_doneButton_whenPressedTwiceBeforeThePageAnswers_shouldCloseOnce() {
        let sheet = SheetNavigation(rootViewController: page)
        webView.answer = false
        webView.isSlow = true

        page.dismissDoneButton()
        page.dismissDoneButton()
        XCTAssertEqual(sheet.dismissCount, 0)

        webView.giveAnswer()
        XCTAssertEqual(sheet.dismissCount, 1)
        XCTAssertEqual(router.presented, nil)
    }

    func test_swipeDown_onADiscussion_shouldBeLockedAndAsk() throws {
        let sheet = SheetNavigation(rootViewController: page)
        webView.answer = true

        sheet.updateSwipes()
        XCTAssertEqual(sheet.isModalInPresentation, true)
        let presentation = try XCTUnwrap(sheet.presentationController)
        XCTAssertEqual(presentation.delegate === sheet, true)

        sheet.presentationControllerDidAttemptToDismiss(presentation)
        XCTAssertEqual(sheet.dismissCount, 0)

        try closeWithoutSaving()
        XCTAssertEqual(sheet.dismissCount, 1)
    }

    func test_swipeDown_whenTheDiscussionIsGoneFromTheSheet_shouldBeFreeAgain() {
        let sheet = SheetNavigation(rootViewController: UIViewController())
        sheet.updateSwipes()
        XCTAssertEqual(sheet.isModalInPresentation, false)

        sheet.setViewControllers([first, page], animated: false)
        sheet.updateSwipes()
        XCTAssertEqual(sheet.isModalInPresentation, true)

        sheet.setViewControllers([first], animated: false)
        sheet.updateSwipes()
        XCTAssertEqual(sheet.isModalInPresentation, false)
    }

    func test_swipeDown_onASheetThatIsLockedAlready_shouldNotAsk() throws {
        let sheet = SheetNavigation(rootViewController: page)
        sheet.isModalInPresentation = true

        sheet.updateSwipes()
        sheet.presentationControllerDidAttemptToDismiss(try XCTUnwrap(sheet.presentationController))

        XCTAssertEqual(sheet.isModalInPresentation, true)
        XCTAssertEqual(sheet.dismissCount, 0)
    }

    // MARK: - Columns and tabs

    func test_hasDiscussion_inColumnsThatAreNotLoaded_shouldFindItOnce() {
        let split = WideSplit()
        split.viewControllers = [UINavigationController(rootViewController: UIViewController()), UINavigationController(rootViewController: page)]
        var answerCount = 0
        webView.answer = true

        XCTAssertEqual(UnsentPages.hasDiscussion(in: split), true)
        UnsentPages.addDiscussions(to: .nothing, in: [split], env: environment) { loss in
            answerCount += 1
            XCTAssertEqual(loss, .discussion)
        }
        XCTAssertEqual(answerCount, 1)
    }

    func test_anotherRowInTheLeftColumn_whenAnAnswerIsWritten_shouldAskFirst() throws {
        let split = WideSplit()
        let detail = CoreNavigationController(rootViewController: page)
        split.viewControllers = [CoreNavigationController(rootViewController: UIViewController()), detail]
        let next = CoreNavigationController(rootViewController: UIViewController())
        webView.answer = true

        split.showDetailViewController(next, sender: nil)
        XCTAssertEqual(split.viewControllers.last, detail)

        try closeWithoutSaving()
        XCTAssertEqual(split.viewControllers.last, next)
    }

    /// The columns are the real ones. The page stands in the hidden one from the start, because the real web page would load on the screen.
    func test_backFromAClass_whenAnAnswerIsWrittenInTheHiddenColumnOfANarrowWindow_shouldAskFirst() throws {
        let classes = DashboardContainerViewController(rootViewController: first) { CoreSplitViewController(style: .doubleColumn) }
        classes.traitOverrides.horizontalSizeClass = .compact
        window.rootViewController = classes
        window.isHidden = false
        window.layoutIfNeeded()
        classes.show(UIViewController(), sender: nil)
        waitUntil(5, shouldFail: true) { classes.viewControllers.count == 2 && classes.transitionCoordinator == nil }
        let split = try XCTUnwrap(classes.topViewController?.children.first as? UISplitViewController)
        waitUntil(5, shouldFail: true) { split.isCollapsed }
        split.setViewController(CoreNavigationController(rootViewController: page), for: .secondary)
        webView.answer = true

        XCTAssertEqual(classes.goesBackWithAQuestion(), true)
        XCTAssertEqual(classes.viewControllers.count, 2)
        // The person does not see the answer.
        let place = UIDevice.current.userInterfaceIdiom == .phone ? "Turn the phone to see it." : "Make the window wider to see it."
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "You have written something that is not sent. " + place)

        try closeWithoutSaving()
        waitUntil(5, shouldFail: true) { classes.viewControllers == [first] }
        window.isHidden = true
        window.rootViewController = nil
    }

    func test_secondTapOnTheTab_whenAnAnswerIsWritten_shouldAskFirst() throws {
        let tabs = UITabBarController()
        tabs.viewControllers = [navigation, UIViewController()]
        webView.answer = true

        XCTAssertEqual(tabs.asksBeforeSecondTap(on: navigation), true)
        XCTAssertEqual(navigation.viewControllers, [first, page])

        try closeWithoutSaving()
        waitUntil(5, shouldFail: true) { navigation.viewControllers == [first] }
        XCTAssertEqual(tabs.asksBeforeSecondTap(on: navigation), false)
    }

    func test_leave_afterTheNextPageOfAModule_shouldNotAskForTheOldOneAgain() {
        let pages = PagesViewController()
        let old = DiscussionPageStub.make(env: environment).page
        pages.setCurrentPage(old)
        XCTAssertEqual(UnsentPages.hasDiscussion(in: pages), true)

        // WHEN the old page stays loaded beside the new one
        pages.setCurrentPage(UIViewController(), direction: .forward)

        XCTAssertEqual(old.parent, pages)
        XCTAssertEqual(UnsentPages.hasDiscussion(in: pages), false)
        XCTAssertEqual(UnsentPages.canHoldAnAnswer(pages), false)
    }

    // MARK: - Private helpers

    private var beginsToSwipe: Bool {
        navigation.loadViewIfNeeded()
        return navigation.interactivePopGestureRecognizer.map { navigation.gestureRecognizerShouldBegin($0) } ?? true
    }

    private func closeWithoutSaving() throws {
        let question = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(question.title, "Close without saving?")
        let close = try XCTUnwrap(question.actions.last as? AlertAction)
        close.handler?(close)
    }

    /// Only the system can put a navigation into another one.
    private final class ColumnNavigation: CoreNavigationController {
        weak var outer: UINavigationController?
        override var parent: UIViewController? { outer }
    }

    /// It is not on the screen, so it only says that it lies over another page.
    private final class SheetNavigation: CoreNavigationController {
        private let below = UIViewController()
        private(set) var dismissCount = 0
        override var presentingViewController: UIViewController? { below }
        override var isBeingDismissed: Bool { dismissCount > 0 }

        override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
            dismissCount += 1
        }
    }

    private final class WideSplit: CoreSplitViewController {
        override var isCollapsed: Bool { false }
    }
}
