//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

class LocalNotificationsInteractorTests: CoreTestCase {
    var testee: LocalNotificationsInteractor!

    override func setUp() {
        super.setUp()
        testee = LocalNotificationsInteractor(notificationCenter: notificationCenter)
    }

    func testNotificationRequest() {
        let request = UNNotificationRequest(
            identifier: "one",
            title: "Title",
            body: "Body",
            route: "/courses"
        )
        XCTAssertEqual(request.content.title, "Title")
        XCTAssertEqual(request.content.body, "Body")
        XCTAssertEqual(request.identifier, "one")
        XCTAssert(request.trigger is UNTimeIntervalNotificationTrigger)
        XCTAssertEqual((request.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval, 1)
        XCTAssertEqual((request.trigger as? UNTimeIntervalNotificationTrigger)?.repeats, false)
        XCTAssertEqual(request.content.userInfo[UNNotificationContent.RouteURLKey] as? String, "/courses")
    }

    func testOfflineSyncCompletedSuccessfullyNotificationSingular() {
        XCTAssertFinish(testee.sendOfflineSyncCompletedSuccessfullyNotification(syncedItemsCount: 1))

        guard let firstNotification = notificationCenter.requests.first else {
            return XCTFail()
        }

        XCTAssertEqual(firstNotification.content.title, "Offline Content Sync Success")
        XCTAssertEqual(firstNotification.content.body, "1 course has been synced.")
    }

    func testOfflineSyncCompletedSuccessfullyNotificationPlural() {
        XCTAssertFinish(testee.sendOfflineSyncCompletedSuccessfullyNotification(syncedItemsCount: 2))

        guard let firstNotification = notificationCenter.requests.first else {
            return XCTFail()
        }

        XCTAssertEqual(firstNotification.content.title, "Offline Content Sync Success")
        XCTAssertEqual(firstNotification.content.body, "2 courses have been synced.")
    }

    func testOfflineSyncFailed() {
        XCTAssertFinish(testee.sendOfflineSyncFailedNotification())

        guard let firstNotification = notificationCenter.requests.first else {
            return XCTFail()
        }

        XCTAssertEqual(firstNotification.content.title, "Offline Content Sync Failed")
        XCTAssertEqual(firstNotification.content.body, "One or more items failed to sync. Please check your internet connection and retry syncing.")
    }

    // MARK: - Hand-in

    func test_sendCompletedNotification_shouldNameAssignment() {
        testee.sendCompletedNotification(courseID: "7", assignmentID: "42", assignmentName: "some assignmentName", of: nil)

        let request = notificationCenter.requests.last
        XCTAssertEqual(request?.content.title, "Handed in")
        XCTAssertEqual(request?.content.body, "some assignmentName")
        XCTAssertEqual(request?.routeURL?.absoluteString, "/courses/7/assignments/42")
    }

    func test_sendCompletedNotification_shouldNameThePersonOnlyIfThereAreSeveralAccounts() {
        let account = LoginSession.make(userID: "id 1", userName: "some name")

        // WHEN there is one account
        LoginSession.clearAll()
        LoginSession.add(account)
        testee.sendCompletedNotification(courseID: "7", assignmentID: "42", assignmentName: "some assignmentName", of: account)
        // THEN
        XCTAssertEqual(notificationCenter.requests.last?.content.body, "some assignmentName")

        // WHEN there are two
        LoginSession.add(.make(userID: "id 2"))
        testee.sendCompletedNotification(courseID: "7", assignmentID: "42", assignmentName: "some assignmentName", of: account)
        // THEN
        XCTAssertEqual(notificationCenter.requests.last?.content.title, "Handed in")
        XCTAssertEqual(notificationCenter.requests.last?.content.body, "some name: some assignmentName")
    }

    func test_sendCompletedNotification_whenFilesAreMissing_shouldSayItWithoutTheirNames() {
        let account = LoginSession.make(userID: "id 1", userName: "some name")
        LoginSession.add(account)
        LoginSession.add(.make(userID: "id 2"))
        let send = { (missingFiles: MissingFiles?) in
            self.testee.sendCompletedNotification(
                courseID: "7",
                assignmentID: "42",
                assignmentName: "some task",
                missingFiles: missingFiles,
                of: account
            )
        }

        send(MissingFiles(arrived: 1, sent: 3, name: nil))
        XCTAssertEqual(notificationCenter.requests.last?.content.title, "Handed in, but files are missing")

        send(MissingFiles(arrived: 1, sent: 2, name: "some file.txt"))
        XCTAssertEqual(notificationCenter.requests.map(\.content.title), ["Handed in, but one file is missing"])
        XCTAssertEqual(notificationCenter.requests.last?.content.body, "some name: some task: 1 of 2 files arrived. All are still here.")

        // WHEN all have arrived
        send(nil)
        // THEN
        XCTAssertEqual(notificationCenter.requests.map(\.content.title), ["Handed in"])
    }

    func test_sendCompletedNotification_whenTwoAccountsHaveTheSameTask_shouldBeOneForEach() {
        let account1 = LoginSession.make(userID: "id 1")
        let account2 = LoginSession.make(userID: "id 2")

        for account in [account1, account1, account2] {
            testee.sendCompletedNotification(courseID: "7", assignmentID: "42", assignmentName: "some assignmentName", of: account)
        }

        XCTAssertEqual(notificationCenter.requests.map(owner), [.otherAccount(account1), .otherAccount(account2)])
    }

    func test_sendCompletedNotification_whenNameIsUnknown() {
        for name in [nil, ""] {
            testee.sendCompletedNotification(courseID: "7", assignmentID: "42", assignmentName: name, of: nil)
            XCTAssertEqual(notificationCenter.requests.last?.content.body, "Your assignment is handed in.")
        }
    }

    func test_sendFailedNotification_shouldNameThePersonAndNotTheTask() {
        let account = LoginSession.make(userID: "id 1", userName: "some name")

        // WHEN
        testee.sendFailedNotification(courseID: "7", assignmentID: "42", of: account)
        // THEN
        let request = notificationCenter.requests.last
        XCTAssertEqual(request?.content.title, "Not handed in")
        XCTAssertEqual(request?.content.body, "some name has an assignment that is not handed in.")
        XCTAssertEqual(request?.routeURL?.absoluteString, "/courses/7/assignments/42")

        // WHEN nobody knows the name
        testee.sendFailedNotification(courseID: "7", assignmentID: "42", of: nil)
        // THEN
        XCTAssertEqual(notificationCenter.requests.last?.content.body, "Open the app and try again.")
    }

    func test_sendFailedNotification_shouldBeOneForEachAccount() {
        let account1 = LoginSession.make(userID: "id 1")
        let account2 = LoginSession.make(userID: "id 2")

        // WHEN
        testee.sendFailedNotification(courseID: "7", assignmentID: "42", of: account1)
        testee.sendFailedNotification(courseID: "7", assignmentID: "43", of: account1)
        testee.sendFailedNotification(courseID: "7", assignmentID: "42", of: account2)
        // THEN
        XCTAssertEqual(notificationCenter.requests.map { $0.routeURL?.lastPathComponent }, ["43", "42"])

        // WHEN the work of one has arrived
        testee.removeFailedNotification(of: account1)
        // THEN
        XCTAssertEqual(notificationCenter.requests.map(owner), [.otherAccount(account2)])
    }

    private func owner(of request: UNNotificationRequest) -> PushNoticeOwner {
        PushNoticeOwner(
            userInfo: request.content.userInfo,
            shown: LoginSession.make(userID: "id 3"),
            sessions: [LoginSession.make(userID: "id 1"), LoginSession.make(userID: "id 2")]
        )
    }

    func test_sendFailedNotification_whenAppIsInFront_shouldNotSayOpenTheApp() {
        LocalNotificationsInteractor.isAppInFront = true
        addTeardownBlock { LocalNotificationsInteractor.isAppInFront = false }

        testee.sendFailedNotification()

        XCTAssertEqual(notificationCenter.requests.last?.content.body, "Try again.")
    }

    func test_showInOpenApp_whenOnAnotherPage_shouldHideOnlySuccess() {
        // WHEN the hand-in has succeeded
        testee.sendCompletedNotification(courseID: "7", assignmentID: "42", assignmentName: nil, of: nil)
        // THEN
        XCTAssertEqual(showLastNotice(over: UIViewController()), [])

        // WHEN the hand-in has failed
        testee.sendFailedNotification(courseID: "7", assignmentID: "42", of: nil)
        // THEN
        XCTAssertEqual(showLastNotice(over: UIViewController()), everything)
        XCTAssertEqual(showLastNotice(over: nil), everything)

        // WHEN a file without an assignment has failed
        testee.sendFailedNotification()
        // THEN
        XCTAssertEqual(showLastNotice(over: UIViewController()), everything)

        // WHEN it is a push
        testee.notify(identifier: "some id", title: "some title", body: "some body", route: nil)
        // THEN
        XCTAssertEqual(showLastNotice(over: UIViewController()), everything)
    }

    func test_showInOpenApp_whenPageShowsFault_shouldOnlyStayInTheList() {
        testee.sendFailedNotification(courseID: "7", assignmentID: "42", of: nil)
        let page = FaultPage()
        let container = UINavigationController(rootViewController: page)
        let window = UIWindow.inTestScene(frame: CGRect(x: 0, y: 0, width: 300, height: 600))

        // WHEN the page is not on the screen
        page.assignmentID = "42"
        // THEN
        XCTAssertEqual(showLastNotice(over: container), everything)

        // WHEN the page is on the screen
        window.rootViewController = container
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        // THEN
        XCTAssertEqual(showLastNotice(over: container), [.list])

        // WHEN the page shows another assignment
        page.assignmentID = "100"
        // THEN
        XCTAssertEqual(showLastNotice(over: container), everything)

        window.isHidden = true
    }

    func test_showInOpenApp_whenPageRefreshes_shouldBeSilentOnlyWithNews() {
        let page = UIViewController()
        let scrollView = UIScrollView(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        var messages = ["1"]
        var messagesOnServer = ["2", "1"]
        page.view.addSubview(scrollView)
        page.openedAddress = URL(string: "/conversations/42")
        page.noticeRefresh = NoticeRefresh(scrollView: { scrollView }, news: { messages }, refresh: { completion in
            messages = messagesOnServer
            completion()
        })
        let window = UIWindow.inTestScene(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        window.rootViewController = page
        window.isHidden = false
        window.layoutIfNeeded()
        let request = makePush(category: "message", url: "https://some.domain.com/conversations/42")

        // WHEN the refresh brings a message
        // THEN
        XCTAssertEqual(show(request, over: page), [.list])

        // WHEN the refresh brings nothing new
        // THEN
        XCTAssertEqual(show(request, over: page), everything)

        // WHEN it is for the parent, and the child's view is open
        messagesOnServer = ["3", "2", "1"]
        // THEN
        XCTAssertEqual(show(request, over: page, owner: .otherAccount(.make(userID: "7"))), everything)
        XCTAssertEqual(messages, ["2", "1"])

        // WHEN another conversation is open
        page.openedAddress = URL(string: "/conversations/100")
        // THEN
        XCTAssertEqual(show(request, over: page), everything)

        // WHEN the page cannot refresh by itself
        page.openedAddress = URL(string: "/conversations/42")
        page.noticeRefresh = nil
        // THEN
        XCTAssertEqual(show(request, over: page), everything)

        window.isHidden = true
    }

    func test_showInOpenApp_whenSomebodyHasWritten_shouldAskForTheNumberOnEachPage() {
        defer { TabBarBadgeCounts.unreadMessageCount = 0 }
        var newsCount = 0
        let subscription = MessageNews.shared.didGetNotice.sink { newsCount += 1 }
        defer { subscription.cancel() }
        var askCount = 0
        api.mock(GetConversationsUnreadCountRequest()) { _ in
            askCount += 1
            return (.init(unread_count: 42), nil, nil)
        }

        // WHEN it is another kind, or for another person
        _ = show(makePush(category: "result", url: "/courses/1/assignments/7"), over: UIViewController())
        _ = show(makePush(category: "message", url: "/conversations/42"), over: UIViewController(), owner: .otherAccount(.make(userID: "7")))
        drainMainQueue()
        // THEN
        XCTAssertEqual(askCount, 0)
        XCTAssertEqual(newsCount, 0)

        // WHEN
        XCTAssertEqual(show(makePush(category: "message", url: "/conversations/42"), over: UIViewController()), everything)
        // THEN
        waitUntil(5, shouldFail: true) { TabBarBadgeCounts.unreadMessageCount == 42 }
        XCTAssertEqual(newsCount, 1)
    }

    func test_handInTexts_shouldExistInSwedish() throws {
        // The app has only Swedish. A key without a Swedish text shows in English, as these did before.
        let path = try XCTUnwrap(Bundle.core.path(forResource: "sv", ofType: "lproj"))
        let swedish = try XCTUnwrap(Bundle(path: path))
        let texts = [
            "Handed in": "Inlämnat",
            "Not handed in": "Inte inlämnat",
            "Your assignment is handed in.": "Din uppgift är inlämnad.",
            "Open the app and try again.": "Öppna appen och försök igen.",
            "Try again.": "Försök igen.",
            "The file was not sent": "Filen skickades inte"
        ]
        for (key, text) in texts {
            XCTAssertEqual(swedish.localizedString(forKey: key, value: nil, table: nil), text)
        }
    }

    // MARK: - Private helpers

    private let everything: UNNotificationPresentationOptions = [.banner, .list, .sound]

    private func showLastNotice(over page: UIViewController?) -> UNNotificationPresentationOptions? {
        notificationCenter.requests.last.flatMap { show($0, over: page) }
    }

    private func show(
        _ request: UNNotificationRequest,
        over page: UIViewController?,
        owner: PushNoticeOwner = .shownPerson
    ) -> UNNotificationPresentationOptions? {
        var result: UNNotificationPresentationOptions?
        let answered = expectation(description: "answered")
        LocalNotificationsInteractor.showInOpenApp(request, over: page, owner: owner, app: .student) {
            result = $0
            answered.fulfill()
        }
        wait(for: [answered], timeout: 7)
        return result
    }

    private func makePush(category: String, url: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = category
        content.userInfo = ["html_url": url]
        return UNNotificationRequest(identifier: "some id", content: content, trigger: nil)
    }

    private final class FaultPage: UIViewController, HandInFaultPage {
        var assignmentID = ""

        func showsFault(ofHandInTo assignmentID: String) -> Bool {
            assignmentID == self.assignmentID
        }
    }
}
