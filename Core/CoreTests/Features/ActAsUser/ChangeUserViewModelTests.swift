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
        let discussion = DiscussionPageStub.make(env: environment)
        discussion.webView.answer = true
        let tabs = UITabBarController()
        tabs.viewControllers = [UIViewController(), UINavigationController(rootViewController: discussion.page)]
        window.rootViewController = tabs

        // WHEN
        testee.logInWithAnotherAccount(from: WeakViewController(UIViewController()))
        // THEN
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, "The answer in the discussion is not sent. Do you want to change user anyway?")
        XCTAssertEqual(login.userChanged, false)

        // WHEN
        let change = try XCTUnwrap(alert.actions.last as? AlertAction)
        change.handler?(change)
        // THEN
        XCTAssertEqual(login.userChanged, true)
    }
}
