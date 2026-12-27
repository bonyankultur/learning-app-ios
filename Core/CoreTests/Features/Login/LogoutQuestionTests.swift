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

final class LogoutQuestionTests: CoreTestCase {

    private var answers: [String] = []

    override func tearDown() {
        answers = []
        super.tearDown()
    }

    func test_ask_whenNothingWaits_shouldLogOutAtOnce() {
        ask()

        XCTAssertEqual(answers, ["logout"])
        XCTAssertNil(router.presented)
    }

    func test_ask_whenWorkWaits_shouldSayThatItWillBeDeleted() throws {
        try addHandIn()

        // WHEN
        ask()
        // THEN
        var alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, "You have things that are not sent. They are deleted if you log out.")
        XCTAssertEqual(alert.actions.map(\.title), ["Log out anyway", "Cancel"])
        XCTAssertEqual(answers, [])

        // WHEN
        try tap(alert.actions.last)
        // THEN
        XCTAssertEqual(answers, ["cancel"])

        // WHEN
        ask()
        alert = try XCTUnwrap(router.presented as? UIAlertController)
        try tap(alert.actions.first)
        // THEN
        XCTAssertEqual(answers, ["cancel", "logout"])
    }

    func test_ask_whenSomethingInTheMemoryIsNotSent_shouldAskFirst() {
        let kept = KeptObject()
        environment.keptForPerson["some name"] = kept

        // WHEN
        ask()
        // THEN
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "You have things that are not sent. They are deleted if you log out.")
        XCTAssertEqual(answers, [])
    }

    func test_ask_whenAnAnswerIsWrittenInADiscussion_shouldAskFirst() throws {
        let discussion = DiscussionPageStub.openInTab(of: window, env: environment)

        // WHEN
        ask()
        // THEN
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, "You have things that are not sent. They are deleted if you log out.")
        XCTAssertEqual(answers, [])

        // WHEN the person only reads
        discussion.webView.answer = false
        ask()
        // THEN
        XCTAssertEqual(answers, ["logout"])
        XCTAssertEqual(router.viewControllerCalls.count, 1)
    }

    func test_ask_whenTheDiscussionIsSlow_shouldAskOnlyOnce() {
        let discussion = DiscussionPageStub.openInTab(of: window, env: environment, isSlow: true)

        ask()
        ask()
        discussion.webView.giveAnswer()

        XCTAssertEqual(answers, ["cancel"])
        XCTAssertEqual(router.viewControllerCalls.count, 1)
    }

    func test_ask_whenTheAccountChangesDuringTheWait_shouldNotAskTheNextPerson() {
        let discussion = DiscussionPageStub.openInTab(of: window, env: environment, isSlow: true)

        ask()
        environment.currentSession = .make(userID: "42")
        discussion.webView.giveAnswer()

        XCTAssertEqual(answers, ["cancel"])
        XCTAssertNil(router.presented)
    }

    func test_removeSavedAccount_whenWorkWaits_shouldAskFirst() throws {
        try addHandIn()
        let testee = SchoolStartViewModel(loginDelegate: login, env: environment, sessions: [currentSession])
        login.session = currentSession

        // WHEN
        testee.remove(currentSession)
        // THEN
        XCTAssertEqual(testee.accounts, [currentSession])
        XCTAssertEqual(login.session, currentSession)

        // WHEN
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        try tap(alert.actions.first)
        // THEN
        XCTAssertEqual(testee.accounts, [])
        XCTAssertNil(login.session)
    }

    // MARK: - Private helpers

    private final class KeptObject: HoldsUnsentWork {
        let hasUnsentWork = true
    }

    private func ask() {
        LogoutQuestion.ask(
            for: currentSession,
            env: environment,
            from: UIViewController(),
            cancel: { self.answers.append("cancel") },
            logout: { self.answers.append("logout") }
        )
    }

    private func addHandIn() throws {
        let file: File = databaseClient.insert()
        file.filename = "name.txt"
        file.batchID = "some batch"
        file.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
        file.uploadError = "some error"
        file.setUser(session: currentSession)
        try databaseClient.save()
    }

    private func tap(_ action: UIAlertAction?) throws {
        let action = try XCTUnwrap(action as? AlertAction)
        action.handler?(action)
    }
}
