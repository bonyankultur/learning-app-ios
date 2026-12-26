//
// This file is part of Canvas.
// Copyright (C) 2024-present  Instructure, Inc.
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
import SwiftUI

class SnackBarProviderTests: XCTestCase {

    func testFindsSnackBarProviderTabbar() {
        let testee = UIViewController()
        let tabBarController = SnackBarProviderTabBar()
        tabBarController.viewControllers = [testee]

        // WHEN
        let snackBarViewModel = testee.findSnackBarViewModel()

        // THEN
        XCTAssertEqual(snackBarViewModel, tabBarController.snackBarViewModel)
    }

    func testAddSnackBarToTabBarController() {
        let testee = SnackBarProviderTabBar()
        XCTAssertEqual(testee.view.subviews.count, 2)

        // WHEN
        testee.addSnackBar()

        // THEN
        XCTAssertEqual(testee.view.subviews.count, 3)
        XCTAssertTrue(testee.view.subviews.last is _UIHostingView<CoreHostingBaseView<SnackWrapper>>)
    }

    func test_snackBarOnScreen_whenPageHasABar_shouldBeThatBar() {
        let testee = UIViewController()
        let tabs = SnackBarProviderTabBar()
        tabs.viewControllers = [UINavigationController(rootViewController: testee)]

        XCTAssertIdentical(testee.snackBarOnScreen(), tabs.snackBarViewModel)
    }

    func test_snackBarOnScreen_whenSheetHasNoBar_shouldGetOneOfItsOwn() {
        let tabs = SnackBarProviderTabBar()
        let testee = UIViewController()
        let sheet = UINavigationController(rootViewController: testee)
        let window = makeWindow(tabs)
        tabs.present(sheet, animated: false)
        waitUntil(5, shouldFail: true) { sheet.view.window != nil }

        let bar = testee.snackBarOnScreen()

        XCTAssertNotIdentical(bar, tabs.snackBarViewModel)
        XCTAssertIdentical(testee.snackBarOnScreen(), bar)
        XCTAssertTrue(sheet.view.subviews.last is _UIHostingView<CoreHostingBaseView<SnackWrapper>>)
        window.isHidden = true
    }

    func test_showSnack_whenTabsAreInsideThePage_shouldStandAboveThem() throws {
        let tabs = UITabBarController()
        tabs.viewControllers = [UIViewController()]
        let testee = SnackBarProviderPage()
        testee.loadViewIfNeeded()
        testee.embed(tabs, in: testee.view)
        testee.addSnackBar()
        let window = makeWindow(testee)

        testee.snackBarViewModel.showSnack("some text")

        let bar = try XCTUnwrap(testee.view.subviews.last)
        let topOfTabs = tabs.tabBar.convert(tabs.tabBar.bounds, to: testee.view).minY
        XCTAssertEqual(bar.frame.maxY, topOfTabs, accuracy: 1)
        XCTAssertLessThan(topOfTabs, testee.view.bounds.maxY)
        window.isHidden = true
    }

    // MARK: - Private helpers

    private func makeWindow(_ page: UIViewController) -> UIWindow {
        let window = UIWindow.inTestScene(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.rootViewController = page
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }
}

class SnackBarProviderTabBar: UITabBarController, SnackBarProvider {
    var snackBarViewModel = SnackBarViewModel()
}

class SnackBarProviderPage: UIViewController, SnackBarProvider {
    let snackBarViewModel = SnackBarViewModel()
}
