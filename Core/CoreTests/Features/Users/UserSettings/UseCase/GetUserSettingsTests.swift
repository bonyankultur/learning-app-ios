//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import XCTest
@testable import Core

final class GetUserSettingsTests: CoreTestCase {

    private static let userID = "some-user-id"

    // MARK: - cacheKey

    func test_cacheKey() {
        let testee = GetUserSettings(userID: Self.userID)
        XCTAssertEqual(testee.cacheKey, "get-user-\(Self.userID)-settings")
    }

    // MARK: - request

    func test_request_path() {
        let testee = GetUserSettings(userID: Self.userID)
        XCTAssertEqual(testee.request.path, "users/\(Self.userID)/settings")
    }

    // MARK: - scope

    func test_scope() {
        let testee = GetUserSettings(userID: Self.userID)
        XCTAssertEqual(testee.scope, Scope(predicate: .all, order: []))
    }

    // MARK: - write

    func test_write_shouldSaveUserSettings() {
        let testee = GetUserSettings()
        let response = APIUserSettings.make(manual_mark_as_read: true)

        testee.write(response: response, urlResponse: nil, to: databaseClient)

        let saved: [UserSettings] = databaseClient.fetch()
        XCTAssertEqual(saved.first?.manualMarkAsRead, true)
    }
}
