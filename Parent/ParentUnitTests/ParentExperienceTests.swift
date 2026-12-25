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
@testable import Parent
import TestsFoundation
import XCTest

final class ParentExperienceTests: ParentTestCase {

    private static let testData = (
        assignmentURL: "https://canvas.instructure.com/courses/7/assignments/30",
        webURL: URL(string: "https://example.com/some-page")!,
        otherStudentID: "42"
    )
    private lazy var testData = Self.testData

    // MARK: - Reminders

    func test_openReminder_shouldOpenPageAndKeepChosenChild() {
        ParentExperience.openReminder(reminder(account: currentSession?.uniqueID), env: env, from: UIViewController())

        XCTAssertEqual(router.lastRoutedTo(URL(string: testData.assignmentURL)!), true)
        XCTAssertEqual(currentStudentID, "1")
    }

    func test_openReminder_whenOtherPersonHasSetIt_shouldOpenNothing() {
        ParentExperience.openReminder(reminder(account: "some other account"), env: env, from: UIViewController())

        XCTAssertEqual(router.calls.isEmpty, true)
    }

    // MARK: - Web pages

    func test_openLimitedWebPage_whenSchoolLimitsWebPages() {
        api.mock(GetUserRequest(userID: "self"), value: .make(permissions: .make(limit_parent_app_web_access: true)))
        ParentExperience.loadWebLimit(env: env)

        XCTAssertEqual(ParentExperience.openLimitedWebPage(testData.webURL, env: env, from: UIViewController()), true)
        XCTAssertEqual((router.viewControllerCalls.last?.0 as? CoreWebViewController)?.isInteractionLimited, true)
    }

    func test_openLimitedWebPage_whenSchoolHasNoLimit_shouldLeavePageToBrowser() {
        api.mock(GetUserRequest(userID: "self"), value: .make(permissions: .make(limit_parent_app_web_access: false)))
        ParentExperience.loadWebLimit(env: env)

        XCTAssertEqual(ParentExperience.openLimitedWebPage(testData.webURL, env: env, from: UIViewController()), false)
        XCTAssertEqual(router.viewControllerCalls.isEmpty, true)
    }

    // MARK: - Private helpers

    private func reminder(account: String?) -> [AnyHashable: Any] {
        [
            RemindableActionURLKey: testData.assignmentURL,
            RemindableStudentIDKey: testData.otherStudentID,
            RemindableAccountKey: account ?? ""
        ]
    }
}
