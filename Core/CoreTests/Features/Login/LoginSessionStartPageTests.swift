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
import XCTest

final class LoginSessionStartPageTests: XCTestCase {

    override func setUp() {
        super.setUp()
        LoginSession.clearAll()
        UserDefaults.standard.removeObject(forKey: LoginSession.startPageKey)
    }

    override func tearDown() {
        LoginSession.clearAll()
        UserDefaults.standard.removeObject(forKey: LoginSession.startPageKey)
        super.tearDown()
    }

    func test_openedAtStart() {
        let last = LoginSession.make(lastUsedAt: .make(year: 2025, month: 9, day: 20), userID: "7")
        LoginSession.add(.make(lastUsedAt: .make(year: 2025, month: 9, day: 15), userID: "42"))
        LoginSession.add(last)

        // WHEN nobody has gone to the start page
        // THEN
        XCTAssertEqual(LoginSession.openedAtStart, last)

        // WHEN the start page was the last page
        LoginSession.startsWithStartPage = true
        // THEN
        XCTAssertEqual(LoginSession.openedAtStart, nil)
        XCTAssertEqual(LoginSession.sessions.count, 2)

        // WHEN somebody has opened an account
        LoginSession.startsWithStartPage = false
        // THEN
        XCTAssertEqual(LoginSession.openedAtStart, last)
    }
}
