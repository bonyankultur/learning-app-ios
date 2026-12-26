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

final class SchoolStartViewModelTests: CoreTestCase {

    private final class Delegate: LoginDelegate {
        var loggedIn: [LoginSession] = []
        var loggedOut: [LoginSession] = []

        func openExternalURL(_ url: URL) {}
        func userDidLogin(session: LoginSession) { loggedIn.append(session) }
        func userDidLogout(session: LoginSession) { loggedOut.append(session) }
    }

    private static let testData = (
        now: Date.make(year: 2025, month: 9, day: 25),
        older: LoginSession.make(lastUsedAt: .make(year: 2025, month: 9, day: 15), userID: "7"),
        newer: LoginSession.make(lastUsedAt: .make(year: 2025, month: 9, day: 20), userID: "42")
    )
    private lazy var testData = Self.testData

    private var testee: SchoolStartViewModel!
    private var delegate: Delegate!

    override func setUp() {
        super.setUp()
        delegate = .init()
        testee = makeViewModel(sessions: [testData.older, testData.newer])
    }

    override func tearDown() {
        testee = nil
        delegate = nil
        Clock.reset()
        super.tearDown()
    }

    // MARK: - Accounts

    func test_accounts_shouldHaveLastUsedFirst() {
        XCTAssertEqual(testee.accounts, [testData.newer, testData.older])
    }

    func test_accounts_shouldNotHaveChildViews() {
        testee = makeViewModel(sessions: [testData.older, testData.older.childView(of: .make(id: "100"))])

        XCTAssertEqual(testee.accounts, [testData.older])
    }

    // MARK: - Open

    func test_open_shouldLogInAsLastUsedAndLeaveTheStartPage() {
        Clock.mockNow(testData.now)

        testee.open(testData.older)

        XCTAssertEqual(delegate.loggedIn, [testData.older])
        XCTAssertEqual(delegate.loggedIn.first?.lastUsedAt, testData.now)
        XCTAssertEqual(delegate.loggedOut, [])
        XCTAssertEqual(window.rootViewController is LoadingViewController, true)
    }

    func test_open_whenLoginHasEndedSinceThePageOpened_shouldKeepTheMarkAndTheNewestToken() {
        LoginSession.clearAll()
        defer { LoginSession.clearAll() }
        LoginSession.add(testData.older)
        LoginSession.markAsEnded(testData.older)

        testee.open(testData.older)

        XCTAssertEqual(delegate.loggedIn, [testData.older])
        XCTAssertEqual(delegate.loggedIn.first?.needsLogin, true)
    }

    func test_open_whenPhoneHasNoNetwork_shouldStayOnTheStartPage() {
        OfflineModeAssembly.mock(OfflineModeInteractorMock(mockIsInOfflineMode: true))

        testee.open(testData.older)

        XCTAssertEqual(delegate.loggedIn, [])
        XCTAssertEqual(testee.accounts.count, 2)
        XCTAssertEqual(window.rootViewController is LoadingViewController, false)
        XCTAssertEqual(router.presented is UIAlertController, true)
    }

    // MARK: - Remove

    func test_remove_shouldLogOutOnlyThatAccount() {
        testee.remove(testData.newer)

        XCTAssertEqual(testee.accounts, [testData.older])
        XCTAssertEqual(delegate.loggedOut, [testData.newer])
        XCTAssertEqual(delegate.loggedIn, [])
    }

    // MARK: - Private helpers

    private func makeViewModel(sessions: Set<LoginSession>) -> SchoolStartViewModel {
        SchoolStartViewModel(loginDelegate: delegate, env: environment, sessions: sessions)
    }
}
