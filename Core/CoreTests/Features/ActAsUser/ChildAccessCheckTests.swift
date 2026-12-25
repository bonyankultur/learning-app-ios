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

final class ChildAccessCheckTests: CoreTestCase {

    private final class Delegate: LoginDelegate {
        var endedViews: [Bool] = []

        func openExternalURL(_ url: URL) {}
        func userDidLogin(session: LoginSession) {}
        func userDidLogout(session: LoginSession) {}
        func childViewDidEnd(_ session: LoginSession, isRefused: Bool) {
            endedViews.append(isRefused)
        }
    }

    private var testee: ChildAccessCheck!
    private var delegate: Delegate!
    private var childSession: LoginSession!

    override func setUp() {
        super.setUp()
        testee = .init(env: environment)
        delegate = .init()
        environment.loginDelegate = delegate
        childSession = currentSession.childView(of: .make(id: "7"))
        environment.currentSession = childSession
        // The check does not end the view under an open page, and another test can leave one on the shared root view controller.
        window.rootViewController = UIViewController()
    }

    override func tearDown() {
        testee = nil
        delegate = nil
        childSession = nil
        super.tearDown()
    }

    func test_verify_whenServerRefusesOnlyTheChild_shouldEndTheView() {
        mockAnswers(child: 401, parent: 200)

        testee.verify(childSession)
        drainMainQueue()

        XCTAssertEqual(delegate.endedViews, [true])
    }

    func test_verify_whenChildIsStillAllowed_shouldKeepTheView() {
        mockAnswers(child: 200, parent: 200)

        testee.verify(childSession)
        drainMainQueue()

        XCTAssertEqual(delegate.endedViews, [])
    }

    func test_verify_whenKeyIsOldOrServerFails_shouldKeepTheView() {
        // WHEN
        mockAnswers(child: 401, parent: 401)
        testee.verify(childSession)
        drainMainQueue()
        // THEN
        XCTAssertEqual(delegate.endedViews, [])

        // WHEN
        mockAnswers(child: 500, parent: 200)
        testee.verify(childSession)
        drainMainQueue()
        // THEN
        XCTAssertEqual(delegate.endedViews, [])
    }

    func test_verify_whenViewCouldNotStart_shouldEndItWithoutRefusal() {
        mockAnswers(child: 500, parent: 200)

        testee.verify(childSession, mustLeave: true)
        drainMainQueue()

        XCTAssertEqual(delegate.endedViews, [false])
    }

    func test_verify_whenParentIsShown_shouldDoNothing() {
        environment.currentSession = currentSession
        mockAnswers(child: 401, parent: 200)

        testee.verify(currentSession)
        testee.verify(childSession)
        drainMainQueue()

        XCTAssertEqual(delegate.endedViews, [])
    }

    // MARK: - Private helpers

    private func mockAnswers(child: Int, parent: Int) {
        mock(session: childSession, status: child)
        mock(session: currentSession, status: parent)
    }

    private func mock(session: LoginSession, status: Int) {
        let url = session.baseURL
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        API(session).mock(GetUserRequest(userID: "self"), value: status == 200 ? .make(id: ID(session.userID)) : nil, response: response)
    }
}
