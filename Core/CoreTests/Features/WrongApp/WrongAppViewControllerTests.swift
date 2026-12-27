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

final class WrongAppViewControllerTests: CoreTestCase {

    private var testee: WrongAppViewController!
    private var loginDelegate: LoginDelegateStub!

    override func setUp() {
        super.setUp()
        loginDelegate = .init()
        testee = .create(delegate: loginDelegate, reason: .noClassYet)
        testee.loadViewIfNeeded()
    }

    override func tearDown() {
        testee = nil
        loginDelegate = nil
        super.tearDown()
    }

    func test_logInAgain_shouldEndTheLoginOfThePersonOnTheScreen() {
        testee.logInAgain()

        XCTAssertEqual(loginDelegate.loggedOut, [currentSession])
        XCTAssertNil(router.presented)
    }

    func test_logInAgain_whenWorkWaits_shouldAskFirst() throws {
        let file: File = databaseClient.insert()
        file.filename = "name.txt"
        file.batchID = "some batch"
        file.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
        file.uploadError = "some error"
        file.setUser(session: currentSession)
        try databaseClient.save()

        // WHEN
        testee.logInAgain()
        // THEN
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, "You have things that are not sent. They are deleted if you log out.")
        XCTAssertEqual(loginDelegate.loggedOut, [])

        // WHEN
        let action = try XCTUnwrap(alert.actions.first as? AlertAction)
        action.handler?(action)
        // THEN
        XCTAssertEqual(loginDelegate.loggedOut, [currentSession])
    }
}

private final class LoginDelegateStub: LoginDelegate {
    private(set) var loggedOut: [LoginSession] = []

    func openExternalURL(_ url: URL) {}
    func userDidLogin(session: LoginSession) {}
    func userDidLogout(session: LoginSession) { loggedOut.append(session) }
    func actAsStudentViewStudent(studentViewStudent: APIUser) {}
}
