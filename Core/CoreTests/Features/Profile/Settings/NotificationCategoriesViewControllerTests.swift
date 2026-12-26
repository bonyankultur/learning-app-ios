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

final class NotificationCategoriesViewControllerTests: CoreTestCase {

    private static let testData = (
        channelID: "42",
        category: "announcement"
    )
    private lazy var testData = Self.testData

    private var testee: NotificationCategoriesViewController!

    override func setUp() {
        super.setUp()
        testee = .create(title: "some title", channelID: testData.channelID, type: .email)
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    func test_header_whenAnUpdateFails_shouldShowAboveTheSavedRowsWithoutAWindow() {
        mockCategories()
        showInWindow()
        waitUntil(5, shouldFail: true) { testee.sections.first?.rows.count == 1 }
        XCTAssertEqual(isHeaderShown, false)

        // WHEN
        api.mock(GetNotificationCategories(channelID: testData.channelID), error: URLError(.timedOut))
        testee.refresh(sender: testee.tableView.refreshControl)
        // THEN
        waitUntil(5, shouldFail: true) { isHeaderShown }
        testee.view.layoutIfNeeded()
        XCTAssertGreaterThan(testee.tableView.tableHeaderView?.bounds.height ?? 0, 16)
        XCTAssertEqual(testee.sections.first?.rows.count, 1)
        XCTAssertEqual(router.presented, nil)

        // WHEN the server answers again
        mockCategories()
        testee.refresh(sender: testee.tableView.refreshControl)
        // THEN
        waitUntil(5, shouldFail: true) { !isHeaderShown }
    }

    func test_error_whenNothingIsSaved_shouldStillShowTheWindow() {
        api.mock(GetNotificationCategories(channelID: testData.channelID), error: URLError(.timedOut))

        showInWindow()

        waitUntil(5, shouldFail: true) { router.presented is UIAlertController }
        XCTAssertEqual(isHeaderShown, false)
    }

    func test_changedSwitch_whenTheServerRefusesIt_shouldKeepItsOwnMessage() {
        mockCategories()
        showInWindow()
        waitUntil(5, shouldFail: true) { testee.sections.first?.rows.count == 1 }
        api.mock(
            PutNotificationCategory(channelID: testData.channelID, category: testData.category, notifications: ["some name"], frequency: .never),
            error: NSError.instructureError("some error")
        )

        testee.update(testData.category, notifications: ["some name"], frequency: .never)

        waitUntil(5, shouldFail: true) { router.presented is UIAlertController }
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "some error")
        XCTAssertEqual(isHeaderShown, false)
    }

    // MARK: - Private helpers

    private var isHeaderShown: Bool { testee.tableView.tableHeaderView is NotUpdatedHeader }

    private func showInWindow() {
        window.rootViewController = UINavigationController(rootViewController: testee)
        window.layoutIfNeeded()
        testee.refresh()
    }

    private func mockCategories() {
        api.mock(
            GetNotificationCategories(channelID: testData.channelID),
            value: .init(notification_preferences: [.make(notification: "some name", category: testData.category, frequency: .daily)])
        )
    }
}
