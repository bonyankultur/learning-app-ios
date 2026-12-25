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
@testable import Core

class HorizontalMenuViewControllerTests: XCTestCase {

    var mock: Mock!

    override func setUp() {
        super.setUp()
        mock = Mock()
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

    func test_underline_shouldFollowThePages() {
        let widths: [CGFloat] = [100, 200, 300]
        let testee = { HorizontalMenuViewController.underline(at: $0, menuCellWidths: widths) }

        XCTAssertEqual(testee(0).left, 0)
        XCTAssertEqual(testee(0).width, 100)
        XCTAssertEqual(testee(0.5).left, 50)
        XCTAssertEqual(testee(0.5).width, 150)
        XCTAssertEqual(testee(2).left, 300)
        XCTAssertEqual(testee(2).width, 300)
        // The page bounces at the ends.
        XCTAssertEqual(testee(-0.2).left, 0)
        XCTAssertEqual(testee(2.2).left, 300)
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
        func accessibilityIdentifier(at: IndexPath) -> String { return "" }

        func menuItemTitle(at: IndexPath) -> String {
            switch at.item {
            case 0: return "A"
            case 1: return "B"
            default: return "error"
            }
        }
    }
}
