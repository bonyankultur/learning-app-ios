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

final class ChangeUserViewModelTests: CoreTestCase {

    private var testee: ChangeUserViewModel!

    override func setUp() {
        super.setUp()
        UnsentRecording.forgetAll()
        window.rootViewController = UIViewController()
        testee = ChangeUserViewModel(env: environment)
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    func test_logInWithAnotherAccount_whenNothingIsLost_shouldNotAsk() {
        testee.logInWithAnotherAccount(from: WeakViewController(UIViewController()))

        XCTAssertEqual(login.userChanged, true)
        XCTAssertNil(router.presented)
    }

    func test_logInWithAnotherAccount_whenAnAnswerInADiscussionIsLost_shouldAskFirst() throws {
        _ = DiscussionPageStub.openInTab(of: window, env: environment)

        // WHEN
        testee.logInWithAnotherAccount(from: WeakViewController(UIViewController()))
        // THEN
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, "Your answer in the discussion is not sent. It can be lost if you change user.")
        XCTAssertEqual(login.userChanged, false)

        // WHEN
        let change = try XCTUnwrap(alert.actions.last as? AlertAction)
        change.handler?(change)
        // THEN
        XCTAssertEqual(login.userChanged, true)
    }
    // MARK: - Child and parent

    func test_select_whenAnAnswerInADiscussionIsLost_shouldAskFirst() throws {
        let parent = LoginSession.make(userID: "7")
        let child = parent.childView(of: .make(id: "42"))
        for (shown, chosen) in [(parent, child), (child, parent)] {
            LoginSession.clearAll()
            LoginSession.add(parent)
            LoginSession.add(shown)
            environment.currentSession = shown
            login.session = shown
            testee = ChangeUserViewModel(env: environment)
            _ = DiscussionPageStub.openInTab(of: window, env: environment)

            // WHEN
            testee.select(.init(session: chosen, isShown: false), from: WeakViewController())
            // THEN
            let alert = try XCTUnwrap(router.presented as? UIAlertController)
            XCTAssertEqual(login.session, shown)

            // WHEN
            let change = try XCTUnwrap(alert.actions.last as? AlertAction)
            change.handler?(change)
            // THEN
            XCTAssertNotEqual(login.session, shown)
        }
    }

    // MARK: - Wait for the discussion

    func test_choice_whenAnotherOneFollowsDuringTheWait_shouldCountOnlyTheFirst() {
        let discussion = DiscussionPageStub.openInTab(of: window, env: environment, isSlow: true)

        testee.logInWithAnotherAccount(from: WeakViewController())
        ChangeUserViewModel(env: environment).logInWithAnotherAccount(from: WeakViewController())
        discussion.webView.giveAnswer()

        XCTAssertEqual(router.viewControllerCalls.count, 1)
    }

    func test_choice_whenTheAccountHasChangedDuringTheWait_shouldDoNothing() {
        let discussion = DiscussionPageStub.openInTab(of: window, env: environment, isSlow: true)

        testee.logInWithAnotherAccount(from: WeakViewController())
        environment.currentSession = .make(userID: "42")
        discussion.webView.giveAnswer()

        XCTAssertNil(router.presented)
        XCTAssertEqual(login.userChanged, false)
    }
}
