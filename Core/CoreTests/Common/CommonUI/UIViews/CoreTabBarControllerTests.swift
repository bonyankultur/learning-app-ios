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

final class CoreTabBarControllerTests: CoreTestCase {

    private var testee: CoreTabBarController!
    private var classes: DashboardWithTransition!
    private var transition: TransitionMock!

    override func setUp() {
        super.setUp()
        transition = .init()
        classes = .init(rootViewController: UIViewController()) { CoreSplitViewController(style: .doubleColumn) }
        classes.tabBarItem.accessibilityIdentifier = "TabBar.coursesTab"
        let calendar = UIViewController()
        calendar.tabBarItem.accessibilityIdentifier = "TabBar.calendarTab"
        testee = .init()
        testee.isPad = true
        testee.traitOverrides.horizontalSizeClass = .regular
        testee.viewControllers = [classes, calendar]
        environment.window = window
        window.rootViewController = testee
        window.isHidden = false
        window.layoutIfNeeded()
    }

    override func tearDown() {
        window.isHidden = true
        window.rootViewController = nil
        environment.window = nil
        testee = nil
        classes = nil
        transition = nil
        super.tearDown()
    }

    // MARK: - Class

    func test_tabs_whenAClassIsOpenInAWideWindow_shouldBeHidden() {
        XCTAssertEqual(testee.isTabBarHidden, false)

        openClass()
        XCTAssertEqual(testee.isTabBarHidden, true)

        classes.popViewController(animated: true)
        waitForTabs(isHidden: false)
    }

    func test_tabs_onAPhone_shouldStay() {
        testee.isPad = false

        openClass()

        XCTAssertEqual(testee.isTabBarHidden, false)
    }

    func test_tabs_whenTheWindowGetsNarrowAndWide_shouldFollowIt() {
        openClass()

        setWidth(.compact)
        waitForTabs(isHidden: false)

        setWidth(.regular)
        waitForTabs(isHidden: true)

        // WHEN the class closes while the window is narrow
        setWidth(.compact)
        classes.popViewController(animated: false)
        waitUntil(5, shouldFail: true) { !classes.isPageOpen }
        setWidth(.regular)
        // THEN
        waitForTabs(isHidden: false)
    }

    // MARK: - Swipe back

    func test_tabs_whenASwipeBackIsStopped_shouldStayAway() {
        openClass()
        transition.isInteractive = true

        startToGoBack()
        XCTAssertEqual(testee.isTabBarHidden, true)

        transition.isCancelled = true
        transition.changeInteraction()
        transition.finish()
        XCTAssertEqual(testee.isTabBarHidden, true)
        XCTAssertEqual(classes.isPageOpen, true)
    }

    func test_tabs_whenASwipeBackIsNotStopped_shouldComeWhenTheFingerLetsGo() {
        openClass()
        transition.isInteractive = true

        startToGoBack()
        XCTAssertEqual(testee.isTabBarHidden, true)

        transition.changeInteraction()
        XCTAssertEqual(testee.isTabBarHidden, false)
    }

    func test_tabs_whenTheWayBackIsCaughtAndStopped_shouldGoAwayAgain() {
        openClass()

        startToGoBack()
        XCTAssertEqual(testee.isTabBarHidden, false)

        transition.isCancelled = true
        transition.finish()
        XCTAssertEqual(testee.isTabBarHidden, true)
    }

    // MARK: - Other ways out

    func test_tabs_whenALinkOpensAnotherTab_shouldComeBack() {
        openClass()

        XCTAssertEqual(testee.openTab(for: "/calendar"), true)
        waitForTabs(isHidden: false)

        // WHEN the person comes back to the open class
        testee.selectedIndex = 0
        // THEN
        waitForTabs(isHidden: true)

        // WHEN a link opens the list of the classes
        XCTAssertEqual(testee.openTab(for: "/courses"), true)
        // THEN
        waitForTabs(isHidden: false)
    }

    func test_tabs_whenTheTabChangesUnderAFullPage_shouldComeBack() {
        openClass()
        let page = UIViewController()
        page.modalPresentationStyle = .fullScreen
        testee.present(page, animated: false)
        waitUntil(5, shouldFail: true) { page.view.window != nil && classes.view.window == nil }
        XCTAssertEqual(testee.isTabBarHidden, true)

        testee.selectedIndex = 1
        testee.dismiss(animated: false)

        waitForTabs(isHidden: false)
    }

    func test_tabs_whenAFullPageClosesOverAClass_shouldStayAway() {
        openClass()
        let page = UIViewController()
        page.modalPresentationStyle = .fullScreen
        testee.present(page, animated: false)
        waitUntil(5, shouldFail: true) { page.view.window != nil && classes.view.window == nil }

        testee.dismiss(animated: false)
        waitUntil(5, shouldFail: true) { classes.view.window != nil }

        XCTAssertEqual(testee.isTabBarHidden, true)
    }

    func test_tabs_whenTheListOfClassesIsReplaced_shouldComeBack() {
        openClass()

        testee.setViewControllers([UIViewController(), UIViewController()], animated: false)

        waitForTabs(isHidden: false)
    }

    // MARK: - Page that needs their place

    func test_tabs_whenAPageAsksForThem_shouldStillStayAwayInAWideClass() {
        openClass()

        environment.tabBar(isVisible: true)

        XCTAssertEqual(testee.isTabBarHidden, true)
    }

    func test_tabs_whenAPageNeedsTheirPlaceInANarrowWindow_shouldBeHiddenUntilItCloses() {
        setWidth(.compact)
        openClass()

        environment.tabBar(isVisible: false)
        XCTAssertEqual(testee.isTabBarHidden, true)

        environment.tabBar(isVisible: true)
        XCTAssertEqual(testee.isTabBarHidden, false)
    }

    // MARK: - Private helpers

    private func openClass(file: StaticString = #filePath, line: UInt = #line) {
        classes.show(UIViewController(), sender: nil)
        waitUntil(5, shouldFail: true, file: file, line: line) {
            classes.isPageOpen && classes.transitionCoordinator == nil
        }
    }

    /// As the system does it: the page before the class is announced, and it can still end in another way.
    private func startToGoBack() {
        transition.from = classes.topViewController
        classes.transition = transition
        classes.navigationController(classes, willShow: classes.viewControllers[0], animated: true)
    }

    private func setWidth(_ width: UIUserInterfaceSizeClass) {
        testee.traitOverrides.horizontalSizeClass = width
        testee.updateTraitsIfNeeded()
    }

    private func waitForTabs(isHidden: Bool, file: StaticString = #filePath, line: UInt = #line) {
        waitUntil(5, shouldFail: true, file: file, line: line) { testee.isTabBarHidden == isHidden }
    }
}

private final class DashboardWithTransition: DashboardContainerViewController {
    var transition: TransitionMock?
    override var transitionCoordinator: UIViewControllerTransitionCoordinator? { transition ?? super.transitionCoordinator }
}

private final class TransitionMock: NSObject, UIViewControllerTransitionCoordinator {
    weak var from: UIViewController?
    var isInteractive = false
    var isCancelled = false

    private var interactionHandlers: [(UIViewControllerTransitionCoordinatorContext) -> Void] = []
    private var completions: [(UIViewControllerTransitionCoordinatorContext) -> Void] = []

    func changeInteraction() {
        isInteractive = false
        interactionHandlers.forEach { $0(self) }
    }

    func finish() {
        completions.forEach { $0(self) }
    }

    func animate(
        alongsideTransition animation: ((UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((UIViewControllerTransitionCoordinatorContext) -> Void)?
    ) -> Bool {
        completion.map { completions.append($0) }
        return true
    }

    func animateAlongsideTransition(
        in view: UIView?,
        animation: ((UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((UIViewControllerTransitionCoordinatorContext) -> Void)?
    ) -> Bool {
        animate(alongsideTransition: animation, completion: completion)
    }

    func notifyWhenInteractionEnds(_ handler: @escaping (UIViewControllerTransitionCoordinatorContext) -> Void) {}
    func notifyWhenInteractionChanges(_ handler: @escaping (UIViewControllerTransitionCoordinatorContext) -> Void) {
        interactionHandlers.append(handler)
    }

    let isAnimated = true
    let presentationStyle = UIModalPresentationStyle.none
    let initiallyInteractive = false
    let isInterruptible = false
    let transitionDuration: TimeInterval = 0
    let percentComplete: CGFloat = 1
    let completionVelocity: CGFloat = 1
    let completionCurve = UIView.AnimationCurve.linear
    let containerView = UIView()
    let targetTransform = CGAffineTransform.identity

    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? { key == .from ? from : nil }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { nil }
}
