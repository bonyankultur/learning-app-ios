//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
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

import Combine
import XCTest
@testable import Core
import UserNotifications

class PushNotificationsInteractorTests: CoreTestCase {
    private let deviceToken = Data([123])
    private let loginSession = LoginSession.make()
    private let pushChannelId = "pushChannelId"

    func testSubscribesToPush() {
        // GIVEN
        let postsPushNotificationRequest = expectation(description: "postsPushNotificationRequest")
        api.mock(PostCommunicationChannelRequest(pushToken: deviceToken)) { _ in
            postsPushNotificationRequest.fulfill()
            return (.make(id: ID(rawValue: self.pushChannelId)), nil, nil)
        }

        let getsIfPushChannelDefaultsAreSet = expectation(description: "getsIfPushChannelDefaultsAreSet")
        api.mock(GetNotificationDefaultsFlagRequest()) { _ in
            getsIfPushChannelDefaultsAreSet.fulfill()
            return (nil, nil, nil)
        }

        let getsPushChannelSettings = expectation(description: "getsPushChannelSettings")
        api.mock(GetNotificationPreferencesRequest(channelID: pushChannelId)) { _ in
            getsPushChannelSettings.fulfill()
            return (.init(notification_preferences: []), nil, nil)
        }

        let putsNewPushChannelSettings = expectation(description: "putsNewPushChannelSettings")
        let putPushChannelSettingsRequest = PutNotificationPreferencesRequest(
            channelID: pushChannelId,
            notifications: [],
            frequency: .immediately
        )
        api.mock(putPushChannelSettingsRequest) { _ in
            putsNewPushChannelSettings.fulfill()
            return (.init(notification_preferences: []), nil, nil)
        }

        let putsThatPushChannelDefaultsAreSet = expectation(description: "putsThatPushChannelDefaultsAreSet")
        api.mock(PutNotificationDefaultsFlagRequest()) { _ in
            putsThatPushChannelDefaultsAreSet.fulfill()
            return (nil, nil, nil)
        }

        // WHEN
        pushNotificationsInteractor.userDidLogin(api: api)
        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)

        // THEN
        wait(
            for: [
                postsPushNotificationRequest,
                getsIfPushChannelDefaultsAreSet,
                getsPushChannelSettings,
                putsNewPushChannelSettings,
                putsThatPushChannelDefaultsAreSet
            ],
            timeout: 1
        )
    }

    func test_userDidLogin_whenParentOpensViewOfChild_shouldNotSubscribe() {
        let childAPI = API(loginSession.childView(of: .make(id: "42")))
        let noRequest = expectation(description: "no request")
        noRequest.isInverted = true
        childAPI.mock(PostCommunicationChannelRequest(pushToken: deviceToken)) { _ in
            noRequest.fulfill()
            return (nil, nil, nil)
        }

        pushNotificationsInteractor.userDidLogin(api: childAPI)
        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)

        wait(for: [noRequest], timeout: 0.5)
    }

    func testNotSubscribesAgainIfDeviceTokenAndLoginSessionNotChanged() {
        // GIVEN
        let postsPushNotificationRequest = expectation(description: "postsPushNotificationRequest")
        api.mock(PostCommunicationChannelRequest(pushToken: deviceToken)) { _ in
            postsPushNotificationRequest.fulfill()
            return (.make(id: ID(rawValue: self.pushChannelId)), nil, nil)
        }

        // WHEN
        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)
        pushNotificationsInteractor.userDidLogin(api: api)
        pushNotificationsInteractor.userDidLogin(api: api)
        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)

        // THEN
        wait(for: [postsPushNotificationRequest])
    }

    func testUnsubscription() {
        // GIVEN
        api.mock(PostCommunicationChannelRequest(pushToken: deviceToken),
                 value: .make(id: ID(rawValue: pushChannelId)))
        let deletesPushNotificationRequest = expectation(description: "deletesPushNotificationRequest")
        api.mock(DeletePushChannelRequest(pushToken: deviceToken)) { _ in
            deletesPushNotificationRequest.fulfill()
            return (nil, nil, nil)
        }
        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)
        pushNotificationsInteractor.userDidLogin(api: api)

        // WHEN
        pushNotificationsInteractor.unsubscribeFromCanvasPushNotifications()

        // THEN
        wait(for: [deletesPushNotificationRequest])
    }

    func testSubscribesAfterUnsubscription() {
        // GIVEN
        let postsPushNotificationRequest = expectation(description: "postsPushNotificationRequest")
        postsPushNotificationRequest.expectedFulfillmentCount = 2
        api.mock(PostCommunicationChannelRequest(pushToken: deviceToken)) { _ in
            postsPushNotificationRequest.fulfill()
            return (.make(id: ID(rawValue: self.pushChannelId)), nil, nil)
        }
        let deletesPushNotificationRequest = expectation(description: "deletesPushNotificationRequest")
        api.mock(DeletePushChannelRequest(pushToken: deviceToken)) { _ in
            deletesPushNotificationRequest.fulfill()
            return (nil, nil, nil)
        }
        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)
        pushNotificationsInteractor.userDidLogin(api: api)
        pushNotificationsInteractor.unsubscribeFromCanvasPushNotifications()

        // WHEN
        pushNotificationsInteractor.userDidLogin(api: api)

        // THEN
        wait(for: [postsPushNotificationRequest, deletesPushNotificationRequest])
    }

    func testResubscribesWhenDeviceTokenChanges() {
        // GIVEN
        let postsPushNotificationRequest = expectation(description: "postsPushNotificationRequest")
        api.mock(PostCommunicationChannelRequest(pushToken: deviceToken)) { _ in
            postsPushNotificationRequest.fulfill()
            return (.make(id: ID(rawValue: self.pushChannelId)), nil, nil)
        }

        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)
        pushNotificationsInteractor.userDidLogin(api: api)

        let newDeviceToken = Data([32])
        let postsNewPushNotificationRequest = expectation(description: "postsNewPushNotificationRequest")
        api.mock(PostCommunicationChannelRequest(pushToken: newDeviceToken)) { _ in
            postsNewPushNotificationRequest.fulfill()
            return (.make(id: ID(rawValue: self.pushChannelId)), nil, nil)
        }

        // WHEN
        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: newDeviceToken)

        // THEN
        wait(for: [postsPushNotificationRequest, postsNewPushNotificationRequest])
    }

    // MARK: - Forget

    func test_forget_whenPersonWasHereLast_shouldRegisterAgainAtNextLogin() {
        var registrations = 0
        api.mock(PostCommunicationChannelRequest(pushToken: deviceToken)) { _ in
            registrations += 1
            return (.make(id: ID(rawValue: self.pushChannelId)), nil, nil)
        }
        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)
        pushNotificationsInteractor.userDidLogin(api: api)

        XCTAssertEqual(pushNotificationsInteractor.forget(currentSession), deviceToken)
        pushNotificationsInteractor.userDidLogin(api: api)

        XCTAssertEqual(registrations, 2)
    }

    func test_forget_whenAnotherPersonWasHereLast_shouldKeepTheirRegistration() {
        var registrations = 0
        api.mock(PostCommunicationChannelRequest(pushToken: deviceToken)) { _ in
            registrations += 1
            return (.make(id: ID(rawValue: self.pushChannelId)), nil, nil)
        }
        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)
        pushNotificationsInteractor.userDidLogin(api: api)

        XCTAssertEqual(pushNotificationsInteractor.forget(.make(userID: "42")), deviceToken)
        pushNotificationsInteractor.userDidLogin(api: api)

        XCTAssertEqual(registrations, 1)
    }

    func test_forget_whenAppHasStartedWithoutPerson_shouldKnowTheAddressFromBefore() {
        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)
        let testee = PushNotificationsInteractor(
            notificationCenter: notificationCenter,
            notificationCenterDelegate: UserNotificationCenterDelegate(),
            logger: logger
        )

        XCTAssertEqual(testee.forget(loginSession), deviceToken)
    }

    // MARK: - Try again

    func test_applicationDidComeToFront_whenRegistrationFailed_shouldTryAgainAtMostOnceAMinute() {
        setUpSchoolWithPush()
        let start = Date.make(year: 2025, month: 9, day: 15)
        var tries = 0
        var answer: (APICommunicationChannel?, URLResponse?, Error?) = (nil, nil, NSError.instructureError("some error"))
        api.mock(PostCommunicationChannelRequest(pushToken: deviceToken)) { _ in
            tries += 1
            return answer
        }
        api.mock(GetNotificationDefaultsFlagRequest(), value: .init(data: "true"))

        Clock.mockNow(start)
        pushNotificationsInteractor.userDidLogin(api: api)
        pushNotificationsInteractor.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)
        XCTAssertEqual(tries, 1)

        // WHEN less than a minute has passed
        Clock.mockNow(start.addingTimeInterval(59))
        pushNotificationsInteractor.applicationDidComeToFront { XCTFail("the address is known") }
        // THEN
        XCTAssertEqual(tries, 1)

        // WHEN a minute has passed, and the server answers again
        answer = (.make(id: ID(rawValue: pushChannelId)), nil, nil)
        Clock.mockNow(start.addingTimeInterval(60))
        pushNotificationsInteractor.applicationDidComeToFront { XCTFail("the address is known") }
        // THEN
        XCTAssertEqual(tries, 2)

        // WHEN the phone is registered
        Clock.mockNow(start.addingTimeInterval(600))
        pushNotificationsInteractor.applicationDidComeToFront { XCTFail("the address is known") }
        // THEN
        XCTAssertEqual(tries, 2)
    }

    func test_applicationDidComeToFront_whenPhoneHasNoAddress_shouldAskSystemAtMostOnceAMinute() {
        setUpSchoolWithPush()
        let start = Date.make(year: 2025, month: 9, day: 15)
        var requests = 0
        Clock.mockNow(start)

        // WHEN nobody is logged in
        pushNotificationsInteractor.applicationDidComeToFront { requests += 1 }
        // THEN
        XCTAssertEqual(requests, 0)

        // WHEN somebody is logged in
        pushNotificationsInteractor.userDidLogin(api: api)
        pushNotificationsInteractor.applicationDidComeToFront { requests += 1 }
        pushNotificationsInteractor.applicationDidComeToFront { requests += 1 }
        // THEN
        XCTAssertEqual(requests, 1)

        // WHEN a minute has passed
        Clock.mockNow(start.addingTimeInterval(60))
        pushNotificationsInteractor.applicationDidComeToFront { requests += 1 }
        // THEN
        XCTAssertEqual(requests, 2)
    }

    func test_applicationDidComeToFront_whenAppIsNotSignedForPush_shouldDoNothing() {
        pushNotificationsInteractor.userDidLogin(api: api)

        pushNotificationsInteractor.applicationDidComeToFront { XCTFail("no push in this app") }
    }

    // MARK: - Private helpers

    private func setUpSchoolWithPush() {
        UserDefaults.standard.set(
            ["host": "some.domain.com", "clientID": "some id", "clientSecret": "some secret", "push": true],
            forKey: SchoolLogin.key
        )
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: SchoolLogin.key)
            Clock.reset()
        }
    }
}
