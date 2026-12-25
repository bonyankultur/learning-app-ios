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
import XCTest

final class PageAddressTests: XCTestCase {

    private static let testData = (
        host: "https://some.domain.com",
        assignment: "/courses/7/assignments/30",
        otherAssignment: "/courses/7/assignments/31",
        handedIn: "/courses/7/assignments/30/submissions/42",
        work: "?submission=88"
    )
    private lazy var testData = Self.testData

    // MARK: - Conversation and news

    func test_isShown_whenMessage_shouldCompareTheWholeAddress() {
        for app in [AppEnvironment.App.student, .teacher, .parent] {
            XCTAssertEqual(isShown(.message, "/conversations/12", at: "/conversations/12?origin=notification", app: app), true)
            XCTAssertEqual(isShown(.message, "/conversations/12", at: "/conversations/13", app: app), false)
            XCTAssertEqual(isShown(.message, "/conversations/12", at: "/conversations", app: app), false)
        }
    }

    func test_isShown_whenNewsIsOpenedFromAnotherList() {
        for page in ["/courses/7/announcements/9", "/courses/7/discussions/9", "/courses/7/discussion_topics/9"] {
            XCTAssertEqual(isShown(.classNews, "/courses/7/discussion_topics/9", at: page, app: .student), true)
        }
        XCTAssertEqual(isShown(.classNews, "/courses/7/discussion_topics/9", at: "/courses/8/announcements/9", app: .student), false)
    }

    func test_isShown_whenSchoolNews_shouldBeFalse() {
        let news = "/accounts/self/account_notifications/4"

        XCTAssertEqual(isShown(.schoolNews, news, at: news, app: .parent), false)
        XCTAssertEqual(isShown(.schoolNews, news, at: "/", app: .student), false)
    }

    // MARK: - Task

    func test_isShown_whenTask() {
        XCTAssertEqual(isShown(.task, testData.assignment, at: testData.assignment, app: .student), true)
        XCTAssertEqual(isShown(.task, testData.assignment, at: testData.handedIn, app: .student), false)
        XCTAssertEqual(isShown(.task, testData.assignment, at: testData.otherAssignment, app: .student), false)

        XCTAssertEqual(isShown(.task, testData.assignment, at: testData.handedIn, app: .parent), true)
        XCTAssertEqual(isShown(.task, testData.assignment, at: testData.otherAssignment, app: .parent), false)
    }

    func test_isShown_whenResult_shouldBeTheTaskOfTheStudent() {
        let result = testData.assignment + testData.work

        XCTAssertEqual(isShown(.result, result, at: testData.assignment, app: .student), true)
        XCTAssertEqual(isShown(.result, result, at: testData.handedIn + "?origin=notification", app: .student), true)
        XCTAssertEqual(isShown(.result, result, at: testData.handedIn, app: .student), false)
        XCTAssertEqual(isShown(.result, result, at: testData.otherAssignment, app: .student), false)

        // The page of a parent does not show the result itself.
        XCTAssertEqual(isShown(.result, result, at: testData.handedIn, app: .parent), false)
    }

    func test_isShown_whenComment_shouldBeOnlyTheHandedInWork() {
        let comment = testData.assignment + testData.work

        XCTAssertEqual(isShown(.comment, comment, at: testData.handedIn + "?selectedAttempt=2", app: .student), true)
        XCTAssertEqual(isShown(.comment, comment, at: testData.assignment, app: .student), false)
        XCTAssertEqual(isShown(.comment, comment, at: testData.handedIn + "?origin=notification", app: .student), false)
        XCTAssertEqual(isShown(.comment, comment, at: testData.handedIn, app: .parent), false)
    }

    func test_isShown_whenHandInForTeacher_shouldBeFalse() {
        XCTAssertEqual(isShown(.handIn, testData.assignment + testData.work, at: testData.assignment, app: .teacher), false)
    }

    // MARK: - Address of a page

    func test_rememberOpenedAddress_shouldKeepTheFirst() {
        let page = UIViewController()

        page.rememberOpenedAddress(.parse("/conversations/12"))
        page.rememberOpenedAddress(.parse("/conversations/13"))

        XCTAssertEqual(page.openedAddress, URL(string: "/conversations/12"))
    }

    func test_rememberOpenedAddress_whenItIsNavigationController_shouldGoToItsPage() {
        let page = UIViewController()
        let navigation = UINavigationController(rootViewController: page)

        navigation.rememberOpenedAddress(.parse("/conversations/12"))

        XCTAssertEqual(navigation.openedAddress, nil)
        XCTAssertEqual(page.openedAddress, URL(string: "/conversations/12"))
    }

    // MARK: - Private helpers

    private func isShown(_ notice: PushNotice, _ address: String, at page: String, app: AppEnvironment.App) -> Bool {
        notice.isShown(at: URL(string: page)!, url: URL(string: testData.host + address)!, app: app)
    }
}
