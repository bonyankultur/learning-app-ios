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
        testee.sendCompletedNotification(courseID: "7", assignmentID: "42", assignmentName: "some assignmentName")

        let request = notificationCenter.requests.last
        XCTAssertEqual(request?.content.title, "Handed in")
        XCTAssertEqual(request?.content.body, "some assignmentName")
        XCTAssertEqual(request?.routeURL?.absoluteString, "/courses/7/assignments/42")
    }

    func test_sendCompletedNotification_whenNameIsUnknown() {
        for name in [nil, ""] {
            testee.sendCompletedNotification(courseID: "7", assignmentID: "42", assignmentName: name)
            XCTAssertEqual(notificationCenter.requests.last?.content.body, "Your assignment is handed in.")
        }
    }

    func test_sendFailedNotification_shouldNameAssignmentAndSayWhatToDo() {
        // WHEN the name is a normal one
        testee.sendFailedNotification(courseID: "7", assignmentID: "42", assignmentName: "some assignmentName")
        // THEN
        XCTAssertEqual(notificationCenter.requests.last?.content.title, "Not handed in")
        XCTAssertEqual(notificationCenter.requests.last?.content.body, "some assignmentName. Open the app and try again.")

        // WHEN the name ends with a question mark
        testee.sendFailedNotification(courseID: "7", assignmentID: "42", assignmentName: "some question?")
        // THEN
        XCTAssertEqual(notificationCenter.requests.last?.content.body, "some question? Open the app and try again.")

        // WHEN the name is not known
        testee.sendFailedNotification(courseID: "7", assignmentID: "42", assignmentName: "")
        // THEN
        XCTAssertEqual(notificationCenter.requests.last?.content.body, "Open the app and try again.")
    }

    func test_isAboutHandIn_shouldBeTrueOnlyForHandIns() throws {
        testee.sendCompletedNotification(courseID: "7", assignmentID: "42", assignmentName: nil)
        XCTAssertEqual(LocalNotificationsInteractor.isAboutHandIn(try XCTUnwrap(notificationCenter.requests.last)), true)

        testee.sendFailedNotification(courseID: "7", assignmentID: "42", assignmentName: nil)
        XCTAssertEqual(LocalNotificationsInteractor.isAboutHandIn(try XCTUnwrap(notificationCenter.requests.last)), true)

        // a file without an assignment
        testee.sendFailedNotification()
        XCTAssertEqual(LocalNotificationsInteractor.isAboutHandIn(try XCTUnwrap(notificationCenter.requests.last)), false)

        // a push has an identifier from the system
        let push = UNNotificationRequest(identifier: "some id", title: "some title", body: "some body", route: nil)
        XCTAssertEqual(LocalNotificationsInteractor.isAboutHandIn(push), false)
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
            "The file was not sent": "Filen skickades inte"
        ]
        for (key, text) in texts {
            XCTAssertEqual(swedish.localizedString(forKey: key, value: nil, table: nil), text)
        }
    }
}
