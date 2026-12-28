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

import TestsFoundation
import XCTest
import UIKit
@testable import Core
import WebKit
import AVKit

class UIViewControllerExtensionsTests: XCTestCase {
    class MockController: UIViewController {
        var dismissAnimated: Bool?
        override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
            dismissAnimated = flag
        }
    }

    func testAddCancelButton() {
        let controller = UIViewController()
        controller.addCancelButton()
        XCTAssertEqual(controller.navigationItem.rightBarButtonItems?.first?.action, #selector(controller.dismissDoneButton))
    }

    /// The first one throws the work away. A person must not take it for the button that sends.
    func test_dismissButtons_shouldSayWhatTheyDo() throws {
        let controller = UIViewController()

        controller.addCancelButton(side: .left)
        let cancel = try XCTUnwrap(controller.navigationItem.leftBarButtonItems?.first)
        XCTAssertEqual(cancel.title, "Cancel")
        XCTAssertEqual(cancel.style, .plain)

        controller.addDoneButton(side: .right)
        let done = try XCTUnwrap(controller.navigationItem.rightBarButtonItems?.first)
        XCTAssertEqual(done.title, "Done")
        XCTAssertEqual(done.style, .prominent)

        for button in [cancel, done] {
            XCTAssertEqual(button.accessibilityIdentifier, "screen.dismiss")
            XCTAssertEqual(button.tintColor?.hexString, Brand.shared.linkColor.hexString)
        }
    }

    func testAddDoneButton() {
        let controller = UIViewController()
        controller.addDoneButton(side: .left)
        XCTAssertEqual(controller.navigationItem.leftBarButtonItems?.first?.action, #selector(controller.dismissDoneButton))
        XCTAssertEqual(controller.navigationItem.leftBarButtonItems?.first?.tintColor?.hexString, Brand.shared.linkColor.hexString)
    }

    func testDismissDoneButton() {
        let controller = MockController()
        controller.dismissDoneButton()
        XCTAssertEqual(controller.dismissAnimated, true)
    }

    func testLoadFromStoryboard() {
        XCTAssertNotNil(LoadingViewController.loadFromStoryboard())
    }

    func testTopMostViewController() {
        let vc = UIViewController()
        XCTAssertEqual(vc.topMostViewController(), vc)
    }

    func test_pagesOnScreen_shouldHaveOnlyWhatAPersonCanSee() {
        let window = UIWindow.inTestScene(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let below = UIViewController()
        let onTop = UIViewController()
        let inside = UIViewController()
        let navigation = UINavigationController()
        navigation.viewControllers = [below, onTop]
        let tabs = UITabBarController()
        tabs.viewControllers = [navigation, UIViewController()]
        onTop.embed(inside, in: onTop.view)

        // WHEN it is not in a window
        // THEN
        XCTAssertEqual(tabs.pagesOnScreen, [tabs])

        // WHEN it is in a window
        window.rootViewController = tabs
        window.isHidden = false
        window.layoutIfNeeded()
        // THEN
        XCTAssertEqual(tabs.pagesOnScreen, [tabs, navigation, onTop, inside])

        window.isHidden = true
    }

    func test_pagesOnScreen_whenPagesStandBesideEachOther_shouldHaveOnlyTheCurrentOne() {
        let window = UIWindow.inTestScene(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let pages = PagesViewController()
        let page1 = UIViewController()
        let page2 = UIViewController()
        window.rootViewController = pages
        window.isHidden = false

        pages.setCurrentPage(page1)
        pages.setCurrentPage(page2, direction: .forward)

        XCTAssertEqual(pages.children.contains(page1), true)
        XCTAssertEqual(pages.pagesOnScreen, [pages, page2])

        window.isHidden = true
    }

    func testEmbed() {
        let parent = UIViewController()
        let child = UIViewController()
        parent.embed(child, in: parent.view)
        XCTAssertEqual(child.parent, parent)
        XCTAssertEqual(child.view.superview, parent.view)
        XCTAssertEqual(parent.view.constraints.count, 4)

        child.unembed()
        XCTAssertNil(child.parent)
        XCTAssertNil(child.view.superview)
        XCTAssertEqual(parent.view.constraints.count, 0)
    }

    func testIsInSplitViewDetail() {
        let controller = UIViewController()
        let split = UISplitViewController()

        let navController = UINavigationController(rootViewController: controller)
        split.viewControllers = [UIViewController(), navController]
        split.addChild(navController)

        XCTAssertTrue(controller.isInSplitViewDetail)

        split.viewControllers = [UINavigationController(rootViewController: controller)]
        XCTAssertFalse(controller.isInSplitViewDetail)

        split.viewControllers = [UIViewController(), controller]
        XCTAssertFalse(controller.isInSplitViewDetail)

        let parent = UIViewController()
        parent.embed(controller, in: parent.view)

        let parentNavController = UINavigationController(rootViewController: parent)
        split.viewControllers = [UIViewController(), parentNavController]
        split.addChild(parentNavController)

        XCTAssertTrue(controller.isInSplitViewDetail)
    }

    func testDisplayModeButtonItem() {
        let controller = UIViewController()
        XCTAssertNil(controller.splitDisplayModeButtonItem)
        let split = UISplitViewController()
        split.addChild(controller)

        XCTAssertNotNil(controller.splitDisplayModeButtonItem)
    }

    func test_stopWebViewPlayback() {
        let parentViewController = UIViewController()

        let mockWebView = MockWKWebView()
        let containerView = UIView()
        let mockNestedWebView = MockWKWebView()

        parentViewController.view.addSubview(mockWebView)
        parentViewController.view.addSubview(containerView)
        containerView.addSubview(mockNestedWebView)

        // WHEN
        parentViewController.pauseWebViewPlayback()

        // THEN
        XCTAssertTrue(mockWebView.pauseAllMediaPlaybackCalled)
        XCTAssertTrue(mockNestedWebView.pauseAllMediaPlaybackCalled)
    }

    func test_findAllChildViewControllers() {
        let parent = UIViewController()

        let child1 = UIViewController()
        let child1_1 = UIViewController()
        child1.addChild(child1_1)

        let child2 = UIViewController()

        parent.addChild(child1)
        parent.addChild(child2)

        // WHEN
        let result = parent.findAllChildViewControllers(ofType: UIViewController.self)

        // THEN
        XCTAssertEqual(result, Set([child1, child1_1, child2]))
    }

    func test_pauseMediaPlayback() {
        let parentViewController = UIViewController()

        let mockPlayer1 = MockAVPlayerViewController()
        let mockPlayer2 = MockAVPlayerViewController()
        let deepNestedPlayer = MockAVPlayerViewController()

        let containerController = UIViewController()
        containerController.addChild(deepNestedPlayer)

        parentViewController.addChild(mockPlayer1)
        parentViewController.addChild(mockPlayer2)
        parentViewController.addChild(containerController)

        // WHEN
        parentViewController.pauseMediaPlayback()

        // THEN
        XCTAssertTrue(mockPlayer1.playerMock.pauseCalled)
        XCTAssertTrue(mockPlayer2.playerMock.pauseCalled)
        XCTAssertTrue(deepNestedPlayer.playerMock.pauseCalled)
    }
}

private class MockWKWebView: WKWebView {
    var pauseAllMediaPlaybackCalled = false

    override func pauseAllMediaPlayback(
        completionHandler: (@MainActor @Sendable () -> Void)? = nil
    ) {
        pauseAllMediaPlaybackCalled = true
    }
}

private class MockAVPlayerViewController: AVPlayerViewController {
    let playerMock = MockAVPlayer()

    init() {
        super.init(nibName: nil, bundle: nil)
        player = playerMock
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private class MockAVPlayer: AVPlayer {
    var pauseCalled = false

    override func pause() {
        pauseCalled = true
    }
}
