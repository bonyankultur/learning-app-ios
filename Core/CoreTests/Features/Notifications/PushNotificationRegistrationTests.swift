//
// This file is part of Canvas.
// Copyright (C) 2024-present  Instructure, Inc.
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
import UserNotifications
import XCTest

class PushNotificationRegistrationTests: CoreTestCase {

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: SchoolLogin.key)
        super.tearDown()
    }

    func test_registerForPushNotifications_shouldLookOnlyInAppWithPush_andNeverAsk() {
        // WHEN the app is not signed for push
        UIApplication.shared.registerForPushNotifications(notificationCenter: notificationCenter)
        // THEN
        XCTAssertEqual(notificationCenter.authorizationStatusCallsCount, 0)

        // WHEN the app is signed for push
        UserDefaults.standard.set(
            ["host": "some.domain.com", "clientID": "some id", "clientSecret": "some secret", "push": true],
            forKey: SchoolLogin.key
        )
        UIApplication.shared.registerForPushNotifications(notificationCenter: notificationCenter)
        // THEN
        XCTAssertEqual(notificationCenter.authorizationStatusCallsCount, 1)
        XCTAssertEqual(notificationCenter.authorizationRequestOptions, nil)
    }
}
