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

import TestsFoundation
import XCTest
@testable import Core

class HorizontalMenuViewControllerTests: XCTestCase {

    var mock: Mock!
    private var window: UIWindow!

    override func setUp() {
        super.setUp()
        mock = Mock()
        window = UIWindow.inTestScene(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        mock = nil
        super.tearDown()
    }

    private func showInWindow() throws -> UICollectionView {
        window.rootViewController = mock
        window.makeKeyAndVisible()
        mock.layoutViewControllers()
        window.layoutIfNeeded()
        return try XCTUnwrap(mock.menu)
    }

    func testTitleForSelectedTab() {
        var title = mock.titleForSelectedTab()
        XCTAssertEqual("A", title)

        mock.collectionView(mock.menu!, didSelectItemAt: IndexPath(item: 1, section: 0))

        title = mock.titleForSelectedTab()
        XCTAssertEqual("B", title)
    }

    func testMenuItemWillBeDisplayed() {
        class MockViewController: UIViewController, HorizontalPagedMenuItem {
            let expectation = XCTestExpectation(description: "Item displayed")
            func menuItemWillBeDisplayed() {
                expectation.fulfill()
            }
        }
        let vc = MockViewController()
        mock.viewControllers.append(vc)
        mock.collectionView(mock.pages!, willDisplay: UICollectionViewCell(), forItemAt: IndexPath(row: 2, section: 0))
        wait(for: [vc.expectation], timeout: 1)
    }

    func testWithoutMenuItem() {
        mock.viewControllers = []
        XCTAssertNoThrow(mock.layoutViewControllers())
        XCTAssertNoThrow(mock.viewWillLayoutSubviews())
    }

    // MARK: - Width of the tabs

    func test_menuCellWidths_whenAllTextsFit_shouldBeEqual() {
        XCTAssertEqual(HorizontalMenuViewController.menuCellWidths(textWidths: [58, 63, 116], available: 402), [134, 134, 134])
        XCTAssertEqual(HorizontalMenuViewController.menuCellWidths(textWidths: [58, 63, 116], available: 375), [125, 125, 125])
        XCTAssertEqual(HorizontalMenuViewController.menuCellWidths(textWidths: [500], available: 402), [402])
        XCTAssertEqual(HorizontalMenuViewController.menuCellWidths(textWidths: [58, 63], available: 0), [0, 0])
        XCTAssertEqual(HorizontalMenuViewController.menuCellWidths(textWidths: [], available: 402), [])
    }

    func test_menuCellWidths_whenOneTextDoesNotFit_shouldFollowTheTexts() {
        // WHEN the tabs still fit beside each other
        var testee = HorizontalMenuViewController.menuCellWidths(textWidths: [70, 80, 147], available: 402)
        // THEN
        XCTAssertEqual(testee, [105, 115, 182])
        XCTAssertEqual(testee.reduce(0, +), 402)

        // WHEN they do not fit, so that the row scrolls
        testee = HorizontalMenuViewController.menuCellWidths(textWidths: [79, 84, 157], available: 402)
        // THEN
        XCTAssertEqual(testee, [111, 116, 189])
        XCTAssertGreaterThan(testee.reduce(0, +), 402)
    }

    func test_underline_shouldFollowThePagesAndCountTheSpaces() {
        let tabs = [
            CGRect(x: 0, y: 0, width: 100, height: 52),
            CGRect(x: 110, y: 0, width: 200, height: 52),
            CGRect(x: 320, y: 0, width: 300, height: 52)
        ]
        let testee = { HorizontalMenuViewController.underline(at: $0, tabs: tabs) }

        XCTAssertEqual(testee(0).left, 0)
        XCTAssertEqual(testee(0).width, 100)
        XCTAssertEqual(testee(0.5).left, 55)
        XCTAssertEqual(testee(0.5).width, 150)
        XCTAssertEqual(testee(1).left, 110)
        XCTAssertEqual(testee(2).left, 320)
        XCTAssertEqual(testee(2).width, 300)
        // The page bounces at the ends.
        XCTAssertEqual(testee(-0.2).left, 0)
        XCTAssertEqual(testee(2.2).left, 320)
    }

    func test_tabs_whenTextsAreLong_shouldHaveNoSpacesAndTheLineUnderTheChosenOne() throws {
        mock.titles = ["short", "a longer title that does not fit in one half of the row"]
        let menu = try showInWindow()
        let first = try XCTUnwrap(menu.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame)
        let second = try XCTUnwrap(menu.layoutAttributesForItem(at: IndexPath(item: 1, section: 0))?.frame)

        XCTAssertLessThan(first.width, second.width)
        XCTAssertEqual(second.minX, first.maxX, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(mock.underlineView).frame.minX, first.minX, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(mock.underlineView).frame.width, first.width, accuracy: 0.5)
    }

    // MARK: - Chosen tab

    func test_chosenTab_shouldHaveItsColourFromTheStart() throws {
        let menu = try showInWindow()

        XCTAssertEqual(menu.cellForItem(at: IndexPath(item: 0, section: 0))?.isSelected, true)
        XCTAssertEqual(menu.cellForItem(at: IndexPath(item: 1, section: 0))?.isSelected, false)
        let cell = try XCTUnwrap(menu.cellForItem(at: IndexPath(item: 0, section: 0)) as? HorizontalMenuViewController.MenuCell)
        XCTAssertEqual(
            cell.title?.textColor.hexString,
            mock.menuItemSelectedColor?.ensureContrast(against: .backgroundLightest).hexString
        )
    }

    func test_chosenTab_whenRowLoadsAgain_shouldStay() throws {
        let menu = try showInWindow()
        mock.collectionView(menu, didSelectItemAt: IndexPath(item: 1, section: 0))

        mock.reload()
        window.layoutIfNeeded()

        XCTAssertEqual(menu.indexPathsForSelectedItems, [IndexPath(item: 1, section: 0)])
        XCTAssertEqual(menu.cellForItem(at: IndexPath(item: 0, section: 0))?.isSelected, false)
    }

    func test_scrollOfTheTabs_shouldNotChooseAPage() {
        mock.collectionView(mock.menu!, didSelectItemAt: IndexPath(item: 1, section: 0))

        mock.scrollViewDidEndDecelerating(mock.menu!)

        XCTAssertEqual(mock.selectedIndexPath.item, 1)
    }

    class Mock: HorizontalMenuViewController, HorizontalPagedMenuDelegate {
        init() {
            super.init(nibName: nil, bundle: nil)
            delegate = self
            layoutViewControllers()
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        var viewControllers: [UIViewController] = [UIViewController(), UIViewController()]
        var menuItemSelectedColor: UIColor? = UIColor.red
        var titles = ["A", "B"]
        func accessibilityIdentifier(at: IndexPath) -> String { return "" }

        func menuItemTitle(at: IndexPath) -> String {
            titles.indices.contains(at.item) ? titles[at.item] : "error"
        }
    }
}
