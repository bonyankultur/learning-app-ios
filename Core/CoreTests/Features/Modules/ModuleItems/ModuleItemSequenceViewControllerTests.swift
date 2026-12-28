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

import Foundation
@testable import Core
import XCTest
@testable import TestsFoundation

class ModuleItemSequenceViewControllerTests: CoreTestCase {
    lazy var controller = ModuleItemSequenceViewController.create(
        env: environment,
        courseID: "1",
        assetType: .moduleItem,
        assetID: "2",
        url: URLComponents(string: "/")!
    )

    override func setUp() {
        super.setUp()

        let prev = APIModuleItem.make(id: "1", module_id: "1", html_url: URL(string: "/prev"))
        let current = APIModuleItem.make(id: "2", module_id: "1", html_url: URL(string: "/current"))
        let next = APIModuleItem.make(id: "3", module_id: "2", html_url: URL(string: "/next"))
        api.mock(
            GetModuleItemSequenceRequest(courseID: "1", assetType: .moduleItem, assetID: prev.id.value),
            value: .make(items: [.make(prev: nil, current: prev, next: current)])
        )
        api.mock(
            GetModuleItemSequenceRequest(courseID: "1", assetType: .moduleItem, assetID: current.id.value),
            value: .make(items: [.make(prev: prev, current: current, next: next)])
        )
        api.mock(
            GetModuleItemSequenceRequest(courseID: "1", assetType: .moduleItem, assetID: next.id.value),
            value: .make(items: [.make(prev: current, current: next, next: nil)])
        )
    }

    func testLayout() throws {
        let routerButton = UIBarButtonItem()
        controller.addNavigationButton(routerButton, side: .left)
        controller.view.layoutIfNeeded()
        var details = controller.pages.currentPage as! ModuleItemDetailsViewController
        XCTAssertEqual(details.courseID, "1")
        XCTAssertEqual(details.moduleID, "1")
        XCTAssertEqual(details.itemID, "2")
        XCTAssertFalse(controller.previousButton.isHidden)
        XCTAssertFalse(controller.nextButton.isHidden)
        XCTAssertEqual(controller.fixedBottomBar, controller.buttonsContainer)
        XCTAssertEqual(controller.fixedBottomBar?.isHidden, false)

        controller.previousButton.sendActions(for: .primaryActionTriggered)
        details = controller.pages.currentPage as! ModuleItemDetailsViewController
        XCTAssertEqual(details.courseID, "1")
        XCTAssertEqual(details.moduleID, "1")
        XCTAssertEqual(details.itemID, "1")
        XCTAssertFalse(controller.nextButton.isHidden)
        XCTAssertTrue(controller.previousButton.isHidden)

        controller.nextButton.sendActions(for: .primaryActionTriggered)
        controller.nextButton.sendActions(for: .primaryActionTriggered)
        details = controller.pages.currentPage as! ModuleItemDetailsViewController
        XCTAssertEqual(details.courseID, "1")
        XCTAssertEqual(details.moduleID, "2")
        XCTAssertEqual(details.itemID, "3")
        XCTAssertTrue(controller.nextButton.isHidden)
        XCTAssertFalse(controller.previousButton.isHidden)

        let leftButton = UIBarButtonItemWithCompletion(title: "", actionHandler: {})
        let rightButton = UIBarButtonItem()
        details.title = "Title 1"
        details.navigationItem.title = "Title 2"
        details.navigationItem.leftBarButtonItems = [leftButton]
        details.navigationItem.rightBarButtonItems = [rightButton]
        details.navigationItem.leftItemsSupplementBackButton = true
        XCTAssertEqual(controller.title, "Title 1")
        XCTAssertEqual(controller.navigationItem.title, "Title 2")
        XCTAssertEqual(controller.navigationItem.leftBarButtonItems, [leftButton, routerButton])
        XCTAssertEqual(controller.navigationItem.rightBarButtonItems, [rightButton])
        XCTAssertTrue(controller.navigationItem.leftItemsSupplementBackButton)
    }

    func test_subtitle_shouldComeFromTheItem() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("There is no subtitle before iOS 26.") }
        controller.view.layoutIfNeeded()
        let item = try XCTUnwrap(controller.pages.currentPage?.navigationItem)

        // WHEN the item has a line under its title
        item.subtitle = "some course"
        item.title = "some file"
        // THEN
        XCTAssertEqual(controller.navigationItem.subtitle, "some course")

        // WHEN the item brings a title view, which has its own second line
        item.titleView = UIView()
        // THEN
        XCTAssertEqual(controller.navigationItem.subtitle, nil)
    }

    func test_openedAddress_whenPersonGoesToNextItem_shouldBeForgotten() {
        controller.openedAddress = URL(string: "/courses/1/assignments/2")
        controller.view.layoutIfNeeded()
        XCTAssertNotNil(controller.openedAddress)

        controller.nextButton.sendActions(for: .primaryActionTriggered)

        XCTAssertEqual(controller.openedAddress, nil)
    }

    func testNotAModuleItem() {
        let url = URLComponents(string: "/courses/1/files/1?origin=module_item_details")!
        router.mock(url) { [environment] in
            FileDetailsViewController
                .create(
                    context: .course("1"),
                    fileID: "1",
                    environment: environment
                )
        }
        api.mock(
            GetModuleItemSequenceRequest(courseID: "1", assetType: .file, assetID: "1"),
            value: .make(items: [.make(current: nil)])
        )
        let controller = ModuleItemSequenceViewController.create(
            env: environment,
            courseID: "1",
            assetType: .file,
            assetID: "1",
            url: URLComponents(string: "/courses/1/files/1")!
        )
        controller.view.layoutIfNeeded()
        XCTAssertNotNil(controller.pages.currentPage as? FileDetailsViewController)
        XCTAssertTrue(controller.buttonsContainer.isHidden)
    }

    func testLoadErrorShouldNotLookLikeUnsupportedItem() {
        let request = GetModuleItemSequenceRequest(courseID: "1", assetType: .moduleItem, assetID: "2")
        api.mock(request, error: NSError.instructureError("some error"))
        controller.view.layoutIfNeeded()
        XCTAssertNil(controller.pages.currentPage as? ExternalURLViewController)
        let errorView = controller.view.subviews.first { $0 is LoadErrorView } as? LoadErrorView
        XCTAssertNotNil(errorView)

        // WHEN the next try gives a good answer
        api.mock(request, value: .make(items: [.make(current: .make(id: "2", module_id: "1"))]))
        errorView?.didTapRetry()
        // THEN
        XCTAssertEqual(controller.view.subviews.contains { $0 is LoadErrorView }, false)
        XCTAssertEqual((controller.pages.currentPage as? ModuleItemDetailsViewController)?.itemID, "2")
    }

    // MARK: - Before the answer

    func test_savedItem_shouldOpenAtOnceAndGetItsButtonsLater() {
        saveModule(items: [.make(id: "2", module_id: "1")])
        let request = api.mock(
            GetModuleItemSequenceRequest(courseID: "1", assetType: .moduleItem, assetID: "2"),
            value: .make(items: [.make(current: .make(id: "2", module_id: "1"), next: .make(id: "3", module_id: "1"))])
        )
        request.suspend()

        // WHEN
        controller.view.layoutIfNeeded()
        // THEN
        let page = controller.pages.currentPage as? ModuleItemDetailsViewController
        XCTAssertEqual(page?.itemID, "2")
        XCTAssertEqual(controller.buttonsHeightConstraint.constant, 56)
        XCTAssertEqual(controller.nextButton.isHidden, true)

        // WHEN the answer comes
        request.resume()
        waitUntil(5, shouldFail: true) { controller.nextButton.isHidden == false }
        // THEN
        XCTAssertEqual(controller.pages.currentPage, page)
        XCTAssertEqual(controller.buttonsHeightConstraint.constant, 56)
        XCTAssertEqual(controller.previousButton.isHidden, true)
    }

    func test_savedItem_whenThereIsNoAnswer_shouldStayWithoutButtons() {
        saveModule(items: [.make(id: "2", module_id: "1")])
        api.mock(GetModuleItemSequenceRequest(courseID: "1", assetType: .moduleItem, assetID: "2"), error: URLError(.timedOut))

        controller.view.layoutIfNeeded()
        drainMainQueue()

        XCTAssertEqual((controller.pages.currentPage as? ModuleItemDetailsViewController)?.itemID, "2")
        XCTAssertEqual(controller.view.subviews.contains { $0 is LoadErrorView }, false)
        XCTAssertEqual(controller.buttonsContainer.isHidden, true)
    }

    func test_savedItem_whenItIsOpenedByItsAddress_shouldOpenOnlyIfItStandsInOnePlace() {
        let cases: [(assignments: [String], itemID: String?)] = [(["7"], "20"), (["7", "7"], nil), (["8"], nil)]
        for (assignments, itemID) in cases {
            saveModule(items: assignments.enumerated().map { index, assignment in
                .make(id: ID("2\(index)"), module_id: "1", content: .assignment(assignment))
            })
            api.mock(GetModuleItemSequenceRequest(courseID: "1", assetType: .assignment, assetID: "7")).suspend()
            let controller = ModuleItemSequenceViewController.create(
                env: environment,
                courseID: "1",
                assetType: .assignment,
                assetID: "7",
                url: URLComponents(string: "/courses/1/assignments/7")!
            )

            controller.view.layoutIfNeeded()

            XCTAssertEqual((controller.pages.currentPage as? ModuleItemDetailsViewController)?.itemID, itemID)
        }
    }

    func test_savedItem_whenItIsInNoModuleAnyMore_shouldNotOpen() {
        saveModule(items: [.make(id: "2", module_id: "1")])
        // The database keeps the item then.
        saveModule(items: [])
        api.mock(GetModuleItemSequenceRequest(courseID: "1", assetType: .moduleItem, assetID: "2")).suspend()

        controller.view.layoutIfNeeded()

        XCTAssertEqual(controller.pages.currentPage is ModuleItemDetailsViewController, false)
    }

    func test_savedItem_whenTheAnswerKnowsNoItem_shouldOpenThePageItself() {
        let page = UIViewController()
        page.navigationItem.title = "some title"
        router.mock("/courses/1/assignments/7?origin=module_item_details") { page }
        saveModule(items: [.make(id: "20", module_id: "1", content: .assignment("7"))])
        let request = api.mock(
            GetModuleItemSequenceRequest(courseID: "1", assetType: .assignment, assetID: "7"),
            value: .make(items: [.make(current: nil)])
        )
        request.suspend()
        let controller = ModuleItemSequenceViewController.create(
            env: environment,
            courseID: "1",
            assetType: .assignment,
            assetID: "7",
            url: URLComponents(string: "/courses/1/assignments/7")!
        )
        controller.view.layoutIfNeeded()
        XCTAssertEqual((controller.pages.currentPage as? ModuleItemDetailsViewController)?.itemID, "20")

        // WHEN
        request.resume()
        // THEN
        waitUntil(5, shouldFail: true) { controller.pages.currentPage == page }
        XCTAssertEqual(controller.navigationItem.title, "some title")
    }

    func test_oldPage_whenThePersonGoesToThePreviousItem_shouldNotOpenBehindIt() throws {
        let page = UIViewController()
        router.mock("/courses/1/pages/7?origin=module_item_details") { page }
        var isLocked = true
        api.mock(GetModuleItem(courseID: "1", moduleID: "1", itemID: "2").request) { _ in
            let item = APIModuleItem.make(
                id: "2",
                module_id: "1",
                content: .page("7"),
                url: URL(string: "/courses/1/pages/7"),
                content_details: .make(locked_for_user: isLocked)
            )
            return (item, nil, nil)
        }
        controller.view.layoutIfNeeded()
        let oldPage = try XCTUnwrap(controller.pages.currentPage as? ModuleItemDetailsViewController)
        waitUntil(5, shouldFail: true) { oldPage.lockedView.isHidden == false }

        // WHEN the person goes back and does the item before
        controller.previousButton.sendActions(for: .primaryActionTriggered)
        XCTAssertNotEqual(controller.pages.currentPage, oldPage)
        isLocked = false
        NotificationCenter.default.post(name: .moduleItemRequirementCompleted, object: nil)
        RunLoop.current.run(until: Date() + 0.5)

        // THEN
        XCTAssertEqual(page.parent, nil)
    }

    private func saveModule(items: [APIModuleItem]) {
        Module.save(.make(id: "1", items: items), forCourse: "1", in: databaseClient)
        try? databaseClient.save()
    }

    func testUnsupportedItem() {
        api.mock(
            GetModuleItemSequenceRequest(courseID: "1", assetType: .moduleItem, assetID: "1"),
            value: .make(items: [.make(current: nil)])
        )
        let controller = ModuleItemSequenceViewController.create(
            env: environment,
            courseID: "1",
            assetType: .moduleItem,
            assetID: "1",
            url: URLComponents(string: "/unsupported-item")!
        )
        controller.view.layoutIfNeeded()
        let details = controller.pages.currentPage as! ExternalURLViewController
        XCTAssertEqual(details.name, "Unsupported Item")
        XCTAssertEqual(details.courseID, "1")
        XCTAssertTrue(details.authenticate)
    }

    func testOfflineMode() {
        _ = ModuleItem.save(.make(id: "item-id", pageId: "my-page"), forCourse: "1", in: databaseClient)
        let prev = APIModuleItem.make(id: "item-id", module_id: "1", html_url: URL(string: "/prev"), pageId: "my-page")
        let current = APIModuleItem.make(id: "2", module_id: "1", html_url: URL(string: "/current"))
        let next = APIModuleItem.make(id: "3", module_id: "2", html_url: URL(string: "/next"))
        api.mock(
            GetModuleItemSequenceRequest(courseID: "1", assetType: .moduleItem, assetID: prev.id.value),
            value: .make(items: [.make(prev: nil, current: prev, next: current)])
        )
        api.mock(
            GetModuleItemSequenceRequest(courseID: "1", assetType: .moduleItem, assetID: current.id.value),
            value: .make(items: [.make(prev: prev, current: current, next: next)])
        )
        api.mock(
            GetModuleItemSequenceRequest(courseID: "1", assetType: .moduleItem, assetID: next.id.value),
            value: .make(items: [.make(prev: current, current: next, next: nil)])
        )

        let offlineModeInteractorMock = OfflineModeInteractorMock(mockIsInOfflineMode: true)
        let controller = ModuleItemSequenceViewController.create(
            env: environment,
            courseID: "1",
            assetType: .page,
            assetID: "my-page",
            url: URLComponents(string: "")!,
            offlineModeInteractor: offlineModeInteractorMock
        )
        controller.view.layoutIfNeeded()
        let details = controller.pages.currentPage as! ModuleItemDetailsViewController
        XCTAssertEqual(details.courseID, "1")
        XCTAssertEqual(details.moduleID, "1")
        XCTAssertEqual(details.itemID, "item-id")
        XCTAssertTrue(controller.previousButton.isHidden)
        XCTAssertFalse(controller.nextButton.isHidden)
    }

    func test_setCurrentPage_shouldTakeTheMenuOfTheBackButtonAwayForEachDiscussion() {
        let list = UIViewController()
        let navigation = CoreNavigationController(rootViewController: list)
        navigation.pushViewController(controller, animated: false)
        controller.loadViewIfNeeded()

        for _ in 0..<2 {
            controller.setCurrentPage(UIViewController(), direction: .forward)
            XCTAssertEqual(list.navigationItem.backBarButtonItem is BackButtonWithoutMenu, false)

            controller.setCurrentPage(DiscussionPageStub.make(env: environment).page, direction: .forward)
            XCTAssertEqual(list.navigationItem.backBarButtonItem is BackButtonWithoutMenu, true)
        }

        controller.setCurrentPage(UIViewController(), direction: .forward)
        XCTAssertEqual(list.navigationItem.backBarButtonItem is BackButtonWithoutMenu, false)
    }

    /// As a class on an iPad: a navigation, two columns in its page, and the module in the navigation of the right column.
    func test_setCurrentPage_inTheRightColumnOfAClass_shouldTurnTheSwipeOfTheClassOffForEachDiscussion() {
        let rightColumn = CoreNavigationController(rootViewController: UIViewController())
        rightColumn.pushViewController(controller, animated: false)
        let columns = UISplitViewController()
        columns.viewControllers = [CoreNavigationController(rootViewController: UIViewController()), rightColumn]
        // The system does it only when the columns are on the screen.
        if rightColumn.parent == nil { columns.addChild(rightColumn) }
        let classPage = UIViewController()
        classPage.addChild(columns)
        let classes = CoreNavigationController(rootViewController: UIViewController())
        classes.pushViewController(classPage, animated: false)
        controller.loadViewIfNeeded()
        let isSwipeOn = { classes.interactiveContentPopGestureRecognizer?.isEnabled }

        controller.setCurrentPage(UIViewController(), direction: .forward)
        XCTAssertEqual(isSwipeOn(), true)

        // WHEN a discussion comes with "Next"
        controller.setCurrentPage(DiscussionPageStub.make(env: environment).page, direction: .forward)
        // THEN
        XCTAssertEqual(isSwipeOn(), false)

        controller.setCurrentPage(UIViewController(), direction: .forward)
        XCTAssertEqual(isSwipeOn(), true)

        // WHEN one comes with "Previous"
        controller.setCurrentPage(DiscussionPageStub.make(env: environment).page, direction: .reverse)
        // THEN
        XCTAssertEqual(isSwipeOn(), false)
    }

    func test_setCurrentPage_stopWebViewPlayback() {
        let viewController = ModuleItemSequenceViewController()
        let playerViewController = MockViewController()
        viewController.pages.setCurrentPage(playerViewController)

        // WHEN
        viewController.setCurrentPage(UIViewController(), direction: .forward)

        // THEN
        XCTAssertTrue(playerViewController.stopWebViewPlaybackCalled)
    }
}

private class MockViewController: UIViewController {
    var stopWebViewPlaybackCalled = false

    override func pauseWebViewPlayback() {
        stopWebViewPlaybackCalled = true
    }
}
