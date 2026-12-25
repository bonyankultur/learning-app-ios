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
import UserNotifications
import XCTest

final class PushNoticeTests: CoreTestCase {

    private static let testData = (
        suite: "PushNoticeTests",
        shownChannel: "100",
        otherChannel: "200",
        assignment: "https://some.domain.com/courses/7/assignments/30",
        work: "88",
        student: "42"
    )
    private lazy var testData = Self.testData

    private var defaults: UserDefaults!
    private var shown: LoginSession!
    private var other: LoginSession!
    private var address: PushNoticeAddress!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: testData.suite)
        shown = makeSession(userID: "10")
        other = makeSession(userID: "20")
        PushNoticeOwner.remember(channel: testData.shownChannel, of: shown, defaults: defaults)
        PushNoticeOwner.remember(channel: testData.otherChannel, of: other, defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: testData.suite)
        defaults = nil
        shown = nil
        other = nil
        address = nil
        super.tearDown()
    }

    // MARK: - Categories

    func test_categories_shouldAddNothingToWhatThePhoneShows() {
        let categories = PushNotice.categories

        XCTAssertEqual(
            categories.map(\.identifier).sorted(),
            ["class_news", "comment", "hand_in", "message", "result", "school_news", "task"]
        )
        for category in categories {
            XCTAssertEqual(category.hiddenPreviewsBodyPlaceholder, "")
            XCTAssertEqual(category.options, [])
        }
    }

    // MARK: - Owner

    func test_owner_whenNoticeIsForShownPerson() {
        XCTAssertEqual(owner(of: testData.shownChannel, shown: shown), .shownPerson)
    }

    func test_owner_whenNoticeNamesNoChannel_shouldBeShownPerson() {
        XCTAssertEqual(PushNoticeOwner(userInfo: [:], shown: shown, sessions: [], defaults: defaults), .shownPerson)
        XCTAssertEqual(PushNoticeOwner(userInfo: [:], shown: nil, sessions: [], defaults: defaults), .shownPerson)
    }

    func test_owner_whenNoticeIsForOtherAccount() {
        XCTAssertEqual(owner(of: testData.otherChannel, shown: shown), .otherAccount(other))

        // on the login page
        XCTAssertEqual(owner(of: testData.shownChannel, shown: nil), .otherAccount(shown))
    }

    func test_owner_whenNoticeNamesTheAccount() {
        let userInfo = [PushNoticeOwner.accountKey: other.uniqueID]

        XCTAssertEqual(PushNoticeOwner(userInfo: userInfo, shown: other, sessions: [shown, other]), .shownPerson)
        XCTAssertEqual(PushNoticeOwner(userInfo: userInfo, shown: shown, sessions: [shown, other]), .otherAccount(other))
        XCTAssertEqual(PushNoticeOwner(userInfo: userInfo, shown: nil, sessions: [shown, other]), .otherAccount(other))
        XCTAssertEqual(PushNoticeOwner(userInfo: userInfo, shown: shown, sessions: [shown]), .notOnThisPhone)
    }

    func test_owner_whenAccountIsUnknownOrLoggedOut_shouldBeNotOnThisPhone() {
        XCTAssertEqual(owner(of: "300", shown: shown), .notOnThisPhone)
        XCTAssertEqual(
            PushNoticeOwner(userInfo: ["channel": testData.otherChannel], shown: shown, sessions: [shown], defaults: defaults),
            .notOnThisPhone
        )
    }

    // MARK: - Address

    func test_address_whenItNamesNoWork_shouldStayTheSame() {
        for path in ["/conversations/12", "/courses/7/assignments/syllabus", "/courses/7/discussion_topics/9"] {
            XCTAssertEqual(page(for: "https://some.domain.com" + path, app: .parent), "https://some.domain.com" + path)
        }
        for app in [AppEnvironment.App.student, .teacher] {
            XCTAssertEqual(page(for: testData.assignment, app: app), testData.assignment)
        }
    }

    func test_address_whenItNamesNoWork_shouldOpenPageOfTheChildWhoHasTheAssignment() {
        mockPeople([APIPersonOfWork(id: ID(testData.work), user_id: ID(testData.student))])

        XCTAssertEqual(page(for: testData.assignment, app: .parent), testData.assignment + "/submissions/" + testData.student)
    }

    func test_address_whenTwoChildrenHaveTheAssignment_shouldLetTheParentChoose() {
        mockPeople([
            APIPersonOfWork(id: "87", user_id: "41", user: .init(name: "some name 1", short_name: "name 1")),
            APIPersonOfWork(id: ID(testData.work), user_id: ID(testData.student), user: .init(name: "name 2", short_name: nil))
        ])
        environment.app = .parent
        address = PushNoticeAddress(env: environment)
        let asked = expectation(description: "asked")
        var children: [PushNoticeAddress.Child] = []

        address.resolve(URL(string: testData.assignment)!, choose: {
            children = $0
            asked.fulfill()
        }, completion: { _ in XCTFail("The app must not choose a child") })
        wait(for: [asked], timeout: 1)

        XCTAssertEqual(children.map(\.name), ["name 1", "name 2"])
        XCTAssertEqual(children.map(\.page.absoluteString), ["41", testData.student].map { testData.assignment + "/submissions/" + $0 })
    }

    func test_address_whenNoChildHasTheAssignment_shouldNotShowOtherChildToParent() {
        mockPeople([])

        XCTAssertEqual(page(for: testData.assignment, app: .parent), nil)
    }

    func test_address_whenItNamesWork_shouldOpenPageOfItsStudent() {
        mockPeople([
            APIPersonOfWork(id: "87", user_id: "41"),
            APIPersonOfWork(id: ID(testData.work), user_id: ID(testData.student))
        ])

        for app in [AppEnvironment.App.parent, .teacher] {
            XCTAssertEqual(
                page(for: testData.assignment + "?submission=" + testData.work, app: app),
                testData.assignment + "/submissions/" + testData.student
            )
        }
    }

    func test_address_whenStudentIsNotFound_shouldNotShowOtherChildToParent() {
        mockPeople([APIPersonOfWork(id: "87", user_id: "41")])
        let url = testData.assignment + "?submission=" + testData.work

        XCTAssertEqual(page(for: url, app: .parent), nil)
        XCTAssertEqual(page(for: url, app: .teacher), testData.assignment)
    }

    func test_address_ofSchoolNews() {
        let url = "https://some.domain.com/accounts/self/account_notifications/4"

        XCTAssertEqual(page(for: url, app: .parent), url)
        XCTAssertEqual(page(for: url, app: .student), "/")
        XCTAssertEqual(page(for: url, app: .teacher), "/")
    }

    // MARK: - Private helpers

    private func owner(of channel: String, shown: LoginSession?) -> PushNoticeOwner {
        PushNoticeOwner(userInfo: ["channel": channel], shown: shown, sessions: [self.shown, other], defaults: defaults)
    }

    private func makeSession(userID: String) -> LoginSession {
        LoginSession(baseURL: URL(string: "https://some.domain.com")!, userID: userID, userName: "some name")
    }

    private func mockPeople(_ people: [APIPersonOfWork]) {
        api.mock(GetPeopleOfWorkRequest(assignmentURL: URL(string: testData.assignment)!)!, value: people)
    }

    private func page(for url: String, app: AppEnvironment.App) -> String? {
        environment.app = app
        address = PushNoticeAddress(env: environment)
        let resolved = expectation(description: "resolved")
        var page: URL?
        address.resolve(URL(string: url)!) {
            page = $0
            resolved.fulfill()
        }
        wait(for: [resolved], timeout: 1)
        return page?.absoluteString
    }
}
