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
import XCTest

final class ActAsUserWindowTests: CoreTestCase {

    private static let testData = (
        barTop: CGFloat(500),
        higherBarTop: CGFloat(400),
        gapAndButton: CGFloat(12 + 48)
    )
    private lazy var testData = Self.testData

    private var testee: ActAsUserWindow!

    override func setUp() {
        super.setUp()
        testee = ActAsUserWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800), loginDelegate: login)
        environment.currentSession = LoginSession.make(userID: "7").childView(of: .make(id: "42"))
        environment.window = testee
    }

    override func tearDown() {
        testee.isHidden = true
        testee.rootViewController = nil
        testee = nil
        super.tearDown()
    }

    // MARK: - Place of the button

    func test_button_whenPageHasNoFixedBar_shouldStandAtTheBottom() {
        show(UIViewController())

        XCTAssertEqual(buttonFrame.maxY, testee.bounds.height - 10)
        XCTAssertEqual(buttonFrame.maxX, testee.bounds.width - 10)
    }

    func test_button_whenPageHasFixedBar_shouldStandAboveIt() {
        let page = BarPage(barTop: testData.barTop)
        show(UINavigationController(rootViewController: page))

        let barTop = page.bar.convert(page.bar.bounds, to: testee).minY
        XCTAssertEqual(buttonFrame.minY, barTop - testData.gapAndButton)
        XCTAssertEqual(buttonFrame.maxX, testee.bounds.width - 10)
    }

    func test_button_whenPageInsideHasFixedBarToo_shouldStandAboveTheHighest() {
        let page = BarPage(barTop: testData.barTop)
        page.loadViewIfNeeded()
        page.embed(BarPage(barTop: testData.higherBarTop), in: page.view)
        show(page)

        XCTAssertEqual(buttonFrame.minY, testData.higherBarTop - testData.gapAndButton)
    }

    func test_button_whenBarGoesAway_shouldGoBackToTheBottom() {
        let page = BarPage(barTop: testData.barTop)
        show(page)

        // WHEN the bar is hidden
        page.bar.isHidden = true
        ActAsUserWindow.fixedBottomBarDidChange()
        testee.layoutIfNeeded()
        // THEN
        XCTAssertEqual(buttonFrame.maxY, testee.bounds.height - 10)

        // WHEN the bar is there again
        page.bar.isHidden = false
        ActAsUserWindow.fixedBottomBarDidChange()
        testee.layoutIfNeeded()
        // THEN
        XCTAssertEqual(buttonFrame.minY, testData.barTop - testData.gapAndButton)

        // WHEN nobody can see the bar
        page.bar.alpha = 0
        ActAsUserWindow.fixedBottomBarDidChange()
        testee.layoutIfNeeded()
        // THEN
        XCTAssertEqual(buttonFrame.maxY, testee.bounds.height - 10)
    }

    func test_button_whenDrawerIsOpenToTheTop_shouldStayAtTheBottom() {
        show(BarPage(barTop: 40))

        XCTAssertEqual(buttonFrame.maxY, testee.bounds.height - 10)
    }

    func test_button_whenSheetOpensAndCloses_shouldKeepItsPlace() {
        let tabs = UITabBarController()
        tabs.viewControllers = [UINavigationController(rootViewController: UIViewController())]
        show(tabs)
        let place = buttonFrame
        XCTAssertEqual(place.maxY, testee.bounds.height - tabs.tabBar.frame.height - 10)

        // WHEN a sheet lies over the page
        let sheet = UIViewController()
        present(sheet, on: tabs)
        // THEN
        XCTAssertEqual(buttonFrame, place)

        // WHEN the page under it moves, as it does for the side menu
        tabs.view.frame.origin.y += 50
        layOutAgain()
        // THEN
        XCTAssertEqual(buttonFrame, place)

        // WHEN the sheet is closed
        tabs.view.frame.origin.y -= 50
        dismissSheet(on: tabs)
        // THEN
        XCTAssertEqual(buttonFrame, place)
    }

    func test_button_whenSheetOpensOverPageWithFixedBar_shouldKeepItsPlace() {
        let page = BarPage(barTop: testData.barTop)
        show(page)
        let place = buttonFrame

        present(UIViewController(), on: page)
        XCTAssertEqual(buttonFrame, place)

        dismissSheet(on: page)
        XCTAssertEqual(buttonFrame, place)
    }

    func test_button_whenSheetHasFixedBar_shouldStandAboveIt() {
        let page = UIViewController()
        show(page)
        let sheet = BarPage(barTop: testData.higherBarTop)
        sheet.modalPresentationStyle = .fullScreen

        present(sheet, on: page)

        let barTop = sheet.bar.convert(sheet.bar.bounds, to: testee).minY
        XCTAssertEqual(buttonFrame.minY, barTop - testData.gapAndButton)
        dismissSheet(on: page)
    }

    // MARK: - Look of the button

    func test_button_shouldShowOnlyItsOwnRing() {
        show(UIViewController())

        XCTAssertEqual(testee.overlay.avatarView.hasBorder, false)
        XCTAssertEqual(testee.overlay.avatarView.subviews.map(\.layer.cornerRadius), [18, 18])
    }

    // MARK: - Question before the end

    func test_stopActing_inChildView_shouldAskToLeaveTheChildByFirstName() {
        environment.currentSession = LoginSession.make(userID: "7").childView(of: .make(id: "42", short_name: "first last"))
        let page = UIViewController()
        show(page)

        testee.overlay.stopActing()

        let question = page.presentedViewController as? UIAlertController
        XCTAssertEqual(question?.title, "Leave first’s view?")
        XCTAssertEqual(question?.message, "You will return to your own account.")
        XCTAssertEqual(question?.actions.map(\.title), ["Leave", "Cancel"])
        page.dismiss(animated: false)
    }

    func test_stopActing_whenAnAnswerInADiscussionIsLost_shouldNameIt() {
        let discussion = DiscussionPageStub.openInTab(of: testee, env: environment, isSlow: true)
        show(discussion.tabs)

        // WHEN the person taps two times
        testee.overlay.stopActing()
        testee.overlay.stopActing()
        // THEN
        XCTAssertNil(discussion.tabs.presentedViewController)

        // WHEN
        discussion.webView.giveAnswer()
        // THEN
        let question = discussion.tabs.presentedViewController as? UIAlertController
        XCTAssertEqual(question?.message, "Your answer in the discussion is not sent. It is lost if you leave.")
        XCTAssertEqual(question?.actions.map(\.title), ["Leave", "Cancel"])
        XCTAssertNil(question?.presentedViewController)
        discussion.tabs.dismiss(animated: false)
    }

    // MARK: - Room below the last row

    func test_room_whenButtonStandsOnPage_shouldEndPageAboveIt() {
        let page = UIViewController()
        show(UINavigationController(rootViewController: page))

        XCTAssertEqual(endOfPage(page), buttonFrame.minY - 8, accuracy: 1)
    }

    func test_room_whenPageLiesAboveBarOfAnother() {
        let outer = BarPage(barTop: testData.barTop)
        let inner = UIViewController()
        outer.loadViewIfNeeded()
        outer.embed(inner, in: outer.view)
        show(outer)

        XCTAssertGreaterThan(inner.additionalSafeAreaInsets.bottom, testData.gapAndButton)
        // The bar itself must not move.
        XCTAssertEqual(outer.additionalSafeAreaInsets.bottom, 0)
    }

    func test_room_whenPageStandsInRowsOfAnother_shouldGoToTheOuterOne() {
        let outer = UIViewController()
        let row = UIViewController()
        let scrollView = UIScrollView(frame: testee.bounds)
        outer.view.addSubview(scrollView)
        outer.embed(row, in: scrollView)
        show(outer)

        XCTAssertGreaterThan(outer.additionalSafeAreaInsets.bottom, 0)
        XCTAssertEqual(row.additionalSafeAreaInsets.bottom, 0)
    }

    func test_room_whenPageGetsItsInnerPageLater_shouldGoToTheInnerOne() {
        let outer = UIViewController()
        show(outer)
        XCTAssertGreaterThan(outer.additionalSafeAreaInsets.bottom, 0)

        let inner = BarPage(barTop: testData.barTop)
        outer.embed(inner, in: outer.view)
        ActAsUserWindow.fixedBottomBarDidChange()
        testee.layoutIfNeeded()

        // The bar of the inner page must not stand higher because of the room.
        XCTAssertEqual(outer.additionalSafeAreaInsets.bottom, 0)
        XCTAssertEqual(inner.additionalSafeAreaInsets.bottom, 0)
    }

    func test_room_whenPageIsAwayFromTheButton_shouldBeZero() {
        let outer = UIViewController()
        let upper = UIViewController()
        outer.addChild(upper)
        outer.view.addSubview(upper.view)
        upper.view.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        show(outer)

        XCTAssertEqual(upper.additionalSafeAreaInsets.bottom, 0)
    }

    func test_roomForButton_shouldBeThereOnlyInTheViewOfAnotherPerson() {
        XCTAssertGreaterThan(ActAsUserWindow.roomForButton, testData.gapAndButton)

        environment.currentSession = .make()
        XCTAssertEqual(ActAsUserWindow.roomForButton, 0)
    }

    // MARK: - Private helpers

    private var buttonFrame: CGRect { testee.overlay.buttonContainer.frame }

    private func endOfPage(_ page: UIViewController) -> CGFloat {
        page.view.convert(page.view.bounds, to: testee).maxY - page.view.safeAreaInsets.bottom
    }

    private func show(_ page: UIViewController) {
        testee.rootViewController = page
        testee.isHidden = false
        testee.setNeedsLayout()
        testee.layoutIfNeeded()
        // The page has its place only now.
        layOutAgain()
    }

    /// UIKit puts the sheet into the window a moment later, also without an animation.
    private func present(_ sheet: UIViewController, on page: UIViewController) {
        page.present(sheet, animated: false)
        waitUntil(5, shouldFail: true) { sheet.viewIfLoaded?.window != nil && !sheet.isBeingPresented }
        layOutAgain()
    }

    private func dismissSheet(on page: UIViewController) {
        page.dismiss(animated: false)
        waitUntil(5, shouldFail: true) { page.presentedViewController == nil }
        layOutAgain()
    }

    private func layOutAgain() {
        ActAsUserWindow.fixedBottomBarDidChange()
        testee.layoutIfNeeded()
    }

    private final class BarPage: UIViewController, FixedBottomBarPage {
        let bar = UIView()
        var fixedBottomBar: UIView? { bar }

        init(barTop: CGFloat) {
            super.init(nibName: nil, bundle: nil)
            bar.frame = CGRect(x: 0, y: barTop, width: 400, height: 56)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.addSubview(bar)
        }
    }
}
