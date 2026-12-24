//
// This file is part of Canvas.
// Copyright (C) 2026-present  Instructure, Inc.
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

final class MobileVerifyTests: XCTestCase {

    private let client = APIVerifyClient(
        authorized: true,
        base_url: URL(string: "https://some.domain.com"),
        client_id: "some-id",
        client_secret: "some-secret"
    )

    override func setUp() {
        super.setUp()
        UserDefaults.standard.set(
            ["host": "some.domain.com", "clientID": "some-id", "clientSecret": "some-secret"],
            forKey: SchoolLogin.key
        )
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: SchoolLogin.key)
        super.tearDown()
    }

    func test_redirectUri_shouldBeOnTheServerOfTheSchool() {
        XCTAssertEqual(MobileVerify.redirectUri, "https://some.domain.com/canvas/login")
    }

    func test_getAuthenticationCode_whenUrlMatchesRedirectUri_shouldReturnCode() {
        let url = URL(string: "https://some.domain.com/canvas/login?code=some-code")!
        XCTAssertEqual(MobileVerify.getAuthenticationCode(client: client, url: url), "some-code")
    }

    func test_getAuthenticationCode_whenUrlDiffers_shouldReturnNil() {
        // WHEN another host
        var url = URL(string: "https://other.domain.com/canvas/login?code=some-code")!
        // THEN
        XCTAssertEqual(MobileVerify.getAuthenticationCode(client: client, url: url), nil)

        // WHEN another path
        url = URL(string: "https://some.domain.com/other/path?code=some-code")!
        // THEN
        XCTAssertEqual(MobileVerify.getAuthenticationCode(client: client, url: url), nil)

        // WHEN no code
        url = URL(string: "https://some.domain.com/canvas/login?error=access_denied")!
        // THEN
        XCTAssertEqual(MobileVerify.getAuthenticationCode(client: client, url: url), nil)
    }

    func test_getAuthenticationCode_whenClientHasNoServer_shouldReturnNil() {
        let client = APIVerifyClient(authorized: true, base_url: nil, client_id: "some-id", client_secret: "some-secret")
        let url = URL(string: "https://some.domain.com/canvas/login?code=some-code")!
        XCTAssertEqual(MobileVerify.getAuthenticationCode(client: client, url: url), nil)
    }
}
