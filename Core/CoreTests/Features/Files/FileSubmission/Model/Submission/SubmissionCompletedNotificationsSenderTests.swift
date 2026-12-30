//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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
import CoreData
import TestsFoundation
import XCTest

class SubmissionCompletedNotificationSenderTests: CoreTestCase {
    func testSuccessNotificationBeingSent() {
        // MARK: - GIVEN

        let account = LoginSession.make(userID: "id 1", userName: "some name")
        let testee = SubmissionCompletedNotificationsSender(
            context: databaseClient,
            account: { account },
            localNotifications: LocalNotificationsInteractor(notificationCenter: notificationCenter)
        )

        let courseID = "1"
        let assignmentID = "1"

        let submission: FileSubmission = databaseClient.insert()
        submission.courseID = courseID
        submission.assignmentID = assignmentID
        submission.assignmentName = "some assignmentName"

        // MARK: - WHEN

        let completionEvent = expectation(description: "completion event fire")
        let subscription = testee.sendSuccessNofitications(
            fileSubmissionID: submission.objectID,
            apiSubmission: APISubmission.make()
        ).sink { _ in
            completionEvent.fulfill()
        }
        receiveValue: { _ in }

        // MARK: - THEN

        let content = UNMutableNotificationContent()
        let contentTitle = "Handed in"
        let contentBody = "some assignmentName"
        content.title = contentTitle
        content.body = contentBody

        let notificationRequestIdentifier = "completed-submission-\(account.uniqueID)-\(courseID)-\(assignmentID)"

        waitForExpectations(timeout: 0.4)

        guard let firedRequest = notificationCenter.requests.first else {
            return XCTFail("Couldn't find UNNotificationRequest with id: \(notificationRequestIdentifier)")
        }

        XCTAssertEqual(firedRequest.identifier, notificationRequestIdentifier)
        XCTAssertEqual(firedRequest.content.title, contentTitle)
        XCTAssertEqual(firedRequest.content.body, contentBody)

        subscription.cancel()
    }

    func test_sendSuccessNotifications_whenServerLeavesOutAFile_shouldSayIt() {
        let testee = SubmissionCompletedNotificationsSender(
            context: databaseClient,
            localNotifications: LocalNotificationsInteractor(notificationCenter: notificationCenter)
        )
        let submission: FileSubmission = databaseClient.insert()
        submission.courseID = "1"
        submission.assignmentID = "2"
        submission.assignmentName = "some name"
        for id in ["5", "6"] {
            let item: FileUploadItem = databaseClient.insert()
            item.apiID = id
            item.fileSubmission = submission
        }

        let subscription = testee
            .sendSuccessNofitications(fileSubmissionID: submission.objectID, apiSubmission: .make(attachments: [.make(id: "5")]))
            .sink { _ in }
        waitUntil(5, shouldFail: true) { !notificationCenter.requests.isEmpty }

        XCTAssertEqual(notificationCenter.requests.last?.content.title, "Handed in, but one file is missing")
        XCTAssertEqual(notificationCenter.requests.last?.content.body, "some name: 1 of 2 files arrived.")
        subscription.cancel()
    }

    func test_sendSuccessNotifications_shouldTellTheOpenPagesOnlyAboutWorkOfTheirPerson() {
        let submission: FileSubmission = databaseClient.insert()
        submission.courseID = "1"
        submission.assignmentID = "2"
        submission.assignmentName = "some name"
        var count = 0
        let pages = NotificationCenter.default.publisher(for: UploadManager.AssignmentSubmittedNotification).sink { _ in count += 1 }
        defer { pages.cancel() }

        for (account, expectedCount) in [(LoginSession.make(userID: "some other id"), 0), (currentSession!, 1)] {
            let testee = SubmissionCompletedNotificationsSender(
                context: databaseClient,
                account: { account },
                localNotifications: LocalNotificationsInteractor(notificationCenter: notificationCenter)
            )
            XCTAssertFinish(testee.sendSuccessNofitications(fileSubmissionID: submission.objectID, apiSubmission: .make()))
            XCTAssertEqual(count, expectedCount)
        }
    }

    func testFailedNotificationBeingSent() {
        // MARK: - GIVEN

        let testee = SubmissionCompletedNotificationsSender(
            context: databaseClient,
            account: { LoginSession.make(userID: "id 1", userName: "some name") },
            localNotifications: LocalNotificationsInteractor(notificationCenter: notificationCenter)
        )

        let courseID = "1"
        let assignmentID = "1"

        let submission: FileSubmission = databaseClient.insert()
        submission.courseID = courseID
        submission.assignmentID = assignmentID
        submission.assignmentName = "some assignmentName"

        // MARK: - WHEN

        testee.sendFailedNotification(fileSubmissionID: submission.objectID)

        // MARK: - THEN

        let content = UNMutableNotificationContent()
        let contentTitle = "Not handed in"
        let contentBody = "some name has an assignment that is not handed in."
        content.title = contentTitle
        content.body = contentBody

        let notificationRequestIdentifier = "failed-submission-" + LoginSession.make(userID: "id 1").uniqueID

        drainMainQueue()
        guard let firedRequest = notificationCenter.requests.first else {
            return XCTFail("Couldn't find UNNotificationRequest with id: \(notificationRequestIdentifier)")
        }

        XCTAssertEqual(firedRequest.identifier, notificationRequestIdentifier)
        XCTAssertEqual(firedRequest.content.title, contentTitle)
        XCTAssertEqual(firedRequest.content.body, contentBody)
    }
}
