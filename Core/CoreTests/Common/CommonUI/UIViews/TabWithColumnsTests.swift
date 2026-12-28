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
    private var columns: UISplitViewController!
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
        window.isHidden = true
        window.rootViewController = nil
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

        let onPhone = UISplitViewController()
        onPhone.viewControllers = [CoreNavigationController(rootViewController: Page())]
        XCTAssertEqual(TabWithColumns.make(with: onPhone, isPad: false), onPhone)
        XCTAssertEqual(onPhone.columnsOfTab, onPhone)

        let withOwnButtons = UISplitViewController()
        withOwnButtons.viewControllers = [CoreNavigationController(rootViewController: UIViewController())]
        XCTAssertEqual(TabWithColumns.make(with: withOwnButtons, isPad: true), withOwnButtons)
    }

    // MARK: - Row

    /// The columns are the real ones, and they change after the window.
    func test_row_shouldHaveTheButtonsOnlyInAWideWindow() throws {
        let row = try XCTUnwrap(testee.topViewController?.navigationItem)

        // WHEN the window is wide
        show(.regular)
        // THEN
        waitUntil(5, shouldFail: true) { leftColumn.isNavigationBarHidden }
        XCTAssertEqual(firstPage.item, row)
        XCTAssertEqual(row.leftBarButtonItems?.first, firstPage.menu)
        XCTAssertEqual(row.leftBarButtonItems?.last?.accessibilityIdentifier, "TabWithColumns.columnButton")
        XCTAssertEqual(row.rightBarButtonItems, [firstPage.add])
        XCTAssertEqual(testee.isNavigationBarHidden, false)

        // WHEN it is narrow
        show(.compact)
        // THEN
        waitUntil(5, shouldFail: true) { testee.isNavigationBarHidden }
        XCTAssertEqual(firstPage.item, firstPage.navigationItem)
        XCTAssertEqual(row.leftBarButtonItems ?? [], [])
        XCTAssertEqual(row.rightBarButtonItems ?? [], [])
        XCTAssertEqual(leftColumn.isNavigationBarHidden, false)

        // WHEN it is wide again
        show(.regular)
        // THEN
        waitUntil(5, shouldFail: true) { leftColumn.isNavigationBarHidden }
        XCTAssertEqual(firstPage.item, row)
        XCTAssertEqual(row.leftBarButtonItems?.count, 3)
        XCTAssertEqual(testee.isNavigationBarHidden, false)
    }

    func test_columnButton_shouldSayWhatItDoes() {
        show(.regular)
        XCTAssertEqual(columnButton?.accessibilityLabel, "Hide List")

        columns.preferredDisplayMode = .secondaryOnly
        testee.updateRow()
        XCTAssertEqual(columnButton?.accessibilityLabel, "Show List")

        columns.preferredDisplayMode = .oneBesideSecondary
        testee.updateRow()
        XCTAssertEqual(columnButton?.accessibilityLabel, "Hide List")
    }

    func test_leftColumn_whenAPageOpensInIt_shouldHaveABarForTheWayBack() {
        show(.regular)
        waitUntil(5, shouldFail: true) { leftColumn.isNavigationBarHidden }

        leftColumn.pushViewController(UIViewController(), animated: false)
        waitUntil(5, shouldFail: true) { !leftColumn.isNavigationBarHidden }

        leftColumn.popViewController(animated: false)
        waitUntil(5, shouldFail: true) { leftColumn.isNavigationBarHidden }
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

    private var columnButton: UIBarButtonItem? { testee.topViewController?.navigationItem.leftBarButtonItems?.last }

    private func show(_ width: UIUserInterfaceSizeClass) {
        testee.traitOverrides.horizontalSizeClass = width
        window.rootViewController = testee
        window.isHidden = false
        window.layoutIfNeeded()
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
