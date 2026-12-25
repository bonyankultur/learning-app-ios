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

import XCTest
@testable import Core

class LoginSessionTests: CoreTestCase {
    func testAddEntry() {
        let entry = LoginSession.make()
        LoginSession.add(entry)
        XCTAssertTrue(LoginSession.sessions.contains(entry))
        XCTAssertEqual(LoginSession.mostRecent, entry)
    }

    func testAddMultipleEntries() {
        let entry1 = LoginSession.make(userID: "1")
        let entry2 = LoginSession.make(userID: "2")
        let entry3 = LoginSession.make(userID: "3")
        LoginSession.add(entry1)
        LoginSession.add(entry2)
        LoginSession.add(entry3)
        XCTAssertEqual(LoginSession.sessions.count, 3)
        XCTAssertEqual(LoginSession.mostRecent, entry3)
    }

    func testAddingSameEntryMultipleTimes() {
        let entry1 = LoginSession.make()
        let entry2 = LoginSession.make(accessToken: "unique", expiresAt: Date(), locale: "zh", refreshToken: "different", userName: "something else")
        LoginSession.add(entry1)
        LoginSession.add(entry2) // should replace
        XCTAssertEqual(LoginSession.sessions.count, 1)
        XCTAssertEqual(LoginSession.sessions.first, entry2)
    }

    func testBaseURLTrailingSlash() {
        let entry1 = LoginSession.make(baseURL: URL(string: "https://canvas.instructure.com/")!)
        let entry2 = LoginSession.make(baseURL: URL(string: "https://canvas.instructure.com")!)
        LoginSession.add(entry1)
        LoginSession.add(entry2) // should replace
        XCTAssertEqual(LoginSession.sessions.count, 1)
        XCTAssertEqual(LoginSession.sessions.first?.baseURL.path, "")
    }

    func testBumpLastUsedAt() {
        let entry = LoginSession.make(lastUsedAt: Date().addingTimeInterval(-100))
        XCTAssertGreaterThan(entry.bumpLastUsedAt().lastUsedAt, entry.lastUsedAt)
        XCTAssertEqual(entry.bumpLastUsedAt(), entry)
    }

    func testMasquerade() {
        let entry1 = LoginSession.make()
        let entry2 = LoginSession.make(masquerader: entry1.baseURL.appendingPathComponent("users").appendingPathComponent("42"))
        XCTAssertNotEqual(entry1, entry2)
        XCTAssertNil(entry1.originalBaseURL)
        XCTAssertNil(entry1.originalUserID)
        XCTAssertNil(entry1.actAsUserID)
        XCTAssertEqual(entry2.originalBaseURL, entry1.baseURL)
        XCTAssertEqual(entry2.originalUserID, "42")
        XCTAssertEqual(entry2.actAsUserID, entry2.userID)
    }

    func testRemoveEntry() {
        let entry = LoginSession.make()
        LoginSession.add(entry)
        XCTAssertTrue(LoginSession.sessions.contains(entry))
        LoginSession.remove(entry)
        XCTAssertFalse(LoginSession.sessions.contains(entry))
    }

    func testClearEntries() {
        let entry = LoginSession.make()
        LoginSession.add(entry)
        XCTAssertEqual(LoginSession.sessions.count, 1)
        LoginSession.clearAll()
        XCTAssertEqual(LoginSession.sessions.count, 0)
    }

    // MARK: - Login that the server has ended

    func test_markAsEnded_shouldMarkOnlyTheSameLogin() {
        LoginSession.clearAll()
        let ended = LoginSession.make(refreshToken: "refresh token 1", userID: "7")
        LoginSession.add(ended)
        LoginSession.add(.make(refreshToken: "refresh token 1", userID: "8"))

        // WHEN
        LoginSession.markAsEnded(ended)
        // THEN
        XCTAssertEqual(LoginSession.sessions.count, 2)
        XCTAssertEqual(savedMark(ofUser: "7"), true)
        XCTAssertEqual(savedMark(ofUser: "8"), nil)

        // WHEN the person has logged in again, and an older request is refused after that
        LoginSession.add(.make(refreshToken: "refresh token 2", userID: "7"))
        LoginSession.markAsEnded(ended)
        // THEN
        XCTAssertEqual(savedMark(ofUser: "7"), nil)

        // WHEN the person has logged out
        LoginSession.clearAll()
        LoginSession.markAsEnded(ended)
        // THEN
        XCTAssertEqual(LoginSession.sessions, [])
    }

    func test_markAsEnded_whenChildViewIsRefused_shouldMarkTheParent() {
        LoginSession.clearAll()
        let parent = LoginSession.make(refreshToken: "some refresh token", userID: "7")
        let childView = parent.childView(of: .make(id: "42"))
        LoginSession.add(parent)
        LoginSession.add(childView)

        LoginSession.markAsEnded(childView)

        XCTAssertEqual(savedMark(ofUser: "7"), true)
        XCTAssertEqual(savedMark(ofUser: "42"), nil)
    }

    func test_needsLogin_shouldStayUntilThereIsNewLogin() {
        let testee = LoginSession.make(needsLogin: true)

        XCTAssertEqual(testee.bumpLastUsedAt().needsLogin, true)
        XCTAssertEqual(testee.refresh(accessToken: "some token", expiresAt: nil).needsLogin, nil)
        XCTAssertEqual(testee.loggedInAgain(with: .make()).needsLogin, nil)
        XCTAssertEqual(testee.childView(of: .make(id: "42")).needsLogin, nil)
    }

    func test_needsLogin_whenOlderVersionHasSavedTheLogin_shouldBeNil() throws {
        let saved = try JSONEncoder().encode(LoginSession.make(userID: "7"))
        XCTAssertEqual(String(data: saved, encoding: .utf8)?.contains("needsLogin"), false)

        let testee = try JSONDecoder().decode(LoginSession.self, from: saved)

        XCTAssertEqual(testee.userID, "7")
        XCTAssertEqual(testee.needsLogin, nil)
    }

    private func savedMark(ofUser userID: String) -> Bool? {
        LoginSession.sessions.first { $0.userID == userID }?.needsLogin
    }

    // MARK: - Another login of the same account

    func test_loggedInAgain_shouldTakeOnlyTheLoginFromTheNewOne() {
        let date1 = Date.make(year: 2025, month: 9, day: 15)
        let date2 = Date.make(year: 2025, month: 9, day: 25)
        let picture = URL(string: "https://instructure.com/picture")
        let testee = LoginSession.make(accessToken: "token 1", lastUsedAt: date1, refreshToken: "refresh token 1", userAvatarURL: picture)
        let newLogin = LoginSession.make(
            accessToken: "token 2",
            expiresAt: date2,
            lastUsedAt: date2,
            refreshToken: "refresh token 2",
            userAvatarURL: nil,
            clientID: "client id 2",
            clientSecret: "client secret 2"
        )

        let result = testee.loggedInAgain(with: newLogin)

        XCTAssertEqual(result.accessToken, "token 2")
        XCTAssertEqual(result.refreshToken, "refresh token 2")
        XCTAssertEqual(result.expiresAt, date2)
        XCTAssertEqual(result.clientID, "client id 2")
        XCTAssertEqual(result.clientSecret, "client secret 2")
        XCTAssertEqual(result.lastUsedAt, date1)
        XCTAssertEqual(result.userAvatarURL, picture)
    }
}
