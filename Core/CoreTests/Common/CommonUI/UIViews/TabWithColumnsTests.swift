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

final class TabWithColumnsTests: CoreTestCase {

    private var testee: TabWithColumns!
    private var columns: Columns!
    private var firstPage: Page!
    private var leftColumn: CoreNavigationController!

    override func setUp() {
        super.setUp()
        firstPage = .init()
        leftColumn = .init(rootViewController: firstPage)
        columns = .init()
        columns.viewControllers = [leftColumn, CoreNavigationController(rootViewController: UIViewController())]
        testee = TabWithColumns.make(with: columns, isPad: true) as? TabWithColumns
    }

    override func tearDown() {
        testee = nil
        columns = nil
        firstPage = nil
        leftColumn = nil
        super.tearDown()
    }

    // MARK: - Make

    func test_make_shouldOnlyChangeATabOnAnIPadWhosePageGivesItsButtons() {
        XCTAssertNotNil(testee)
        XCTAssertEqual(testee.columnsOfTab, columns)

        let onPhone = Columns()
        onPhone.viewControllers = [CoreNavigationController(rootViewController: Page())]
        XCTAssertEqual(TabWithColumns.make(with: onPhone, isPad: false), onPhone)
        XCTAssertEqual(onPhone.columnsOfTab, onPhone)

        let withOwnButtons = Columns()
        withOwnButtons.viewControllers = [CoreNavigationController(rootViewController: UIViewController())]
        XCTAssertEqual(TabWithColumns.make(with: withOwnButtons, isPad: true), withOwnButtons)
    }

    // MARK: - Row

    func test_row_shouldHaveTheButtonsOnlyInAWideWindow() throws {
        // WHEN the window is wide
        testee.updateRow()
        // THEN
        let row = try XCTUnwrap(testee.topViewController?.navigationItem)
        XCTAssertEqual(firstPage.item, row)
        XCTAssertEqual(row.leftBarButtonItems?.first, firstPage.menu)
        XCTAssertEqual(row.leftBarButtonItems?.last?.accessibilityIdentifier, "TabWithColumns.columnButton")
        XCTAssertEqual(row.rightBarButtonItems, [firstPage.add])
        XCTAssertEqual(testee.isNavigationBarHidden, false)
        XCTAssertEqual(leftColumn.isNavigationBarHidden, true)

        // WHEN it is narrow
        columns.isNarrow = true
        testee.updateRow()
        // THEN
        XCTAssertEqual(firstPage.item, firstPage.navigationItem)
        XCTAssertEqual(row.leftBarButtonItems ?? [], [])
        XCTAssertEqual(row.rightBarButtonItems ?? [], [])
        XCTAssertEqual(testee.isNavigationBarHidden, true)
        XCTAssertEqual(leftColumn.isNavigationBarHidden, false)

        // WHEN it is wide again
        columns.isNarrow = false
        testee.updateRow()
        // THEN
        XCTAssertEqual(firstPage.item, row)
        XCTAssertEqual(row.leftBarButtonItems?.count, 3)
        XCTAssertEqual(leftColumn.isNavigationBarHidden, true)
    }

    func test_leftColumn_whenAPageOpensInIt_shouldHaveABarForTheWayBack() {
        testee.updateRow()

        let page = UIViewController()
        leftColumn.pushViewController(page, animated: false)
        testee.navigationController(leftColumn, willShow: page, animated: false)
        XCTAssertEqual(leftColumn.isNavigationBarHidden, false)

        leftColumn.popViewController(animated: false)
        testee.navigationController(leftColumn, willShow: firstPage, animated: false)
        XCTAssertEqual(leftColumn.isNavigationBarHidden, true)
    }

    // MARK: - Tabs

    func test_secondTapOnTheTab_shouldGoBackInTheLeftColumn() {
        let tabs = UITabBarController()
        tabs.viewControllers = [testee]
        leftColumn.pushViewController(UIViewController(), animated: false)

        tabs.resetSelectedViewController()

        waitUntil(5, shouldFail: true) { leftColumn.viewControllers == [firstPage] }
    }

    func test_topMostPage_shouldBeTheColumns() {
        XCTAssertEqual(testee.topMostViewController(), columns)
    }

    // MARK: - Private helpers

    private final class Columns: UISplitViewController {
        var isNarrow = false
        override var isCollapsed: Bool { isNarrow }
    }

    private final class Page: UIViewController, PageWithTopRow {
        let menu = UIBarButtonItem()
        let add = UIBarButtonItem()
        private(set) var item: UINavigationItem?

        func putButtons(in topRow: UINavigationItem?) {
            item = topRow ?? navigationItem
            item?.leftBarButtonItem = menu
            item?.rightBarButtonItem = add
        }
    }
}
