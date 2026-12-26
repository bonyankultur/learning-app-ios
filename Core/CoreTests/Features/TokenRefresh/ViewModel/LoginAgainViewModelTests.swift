//
// This file is part of Canvas.
// Copyright (C) 2025-present  Instructure, Inc.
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

import Combine
@testable import Core
import TestsFoundation
import XCTest

class LoginAgainViewModelTests: CoreTestCase {
    var subscriptions = Set<AnyCancellable>()
    let rootViewController = UIViewController()
    let newSession = LoginSession.make(refreshToken: "refreshed!")

    override func setUp() {
        super.setUp()
        // As in the app: the page that is on top asks. The questions come above the top page of the window.
        window.rootViewController = rootViewController
    }

    override func tearDown() {
        subscriptions = []
        super.tearDown()
    }

    func test_loginFlow() throws {
        let testee = LoginAgainViewModel()
        let newSessionReceived = expectation(description: "New session received")
        let streamCompleted = expectation(description: "Stream completed")

        // WHEN
        testee
            .askUserToLogin(
                host: "https://instructure.com",
                owner: "some name",
                wrongPerson: nil,
                canChangeUser: false,
                loss: .nothing,
                rootViewController: rootViewController,
                router: router
            )
            .sink(
                receiveCompletion: { completion in
                    if case .finished = completion {
                        streamCompleted.fulfill()
                    }
                },
                receiveValue: { [newSession] session in
                    XCTAssertEqual(session, newSession)
                    newSessionReceived.fulfill()
                }
            )
            .store(in: &subscriptions)

        // THEN
        waitUntil(5) { router.presented is UIAlertController }
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.title, "Log In Again")
        XCTAssertEqual(alert.message, "Log in as some name to continue.")
        let okAction = try XCTUnwrap(alert.actions.first as? AlertAction)

        // WHEN - User taps on OK button
        okAction.handler?(okAction)

        // THEN - Login Screen gets presented
        waitUntil(5) { router.presented is LoginWebViewController }
        let loginController = try XCTUnwrap(router.presented as? LoginWebViewController)

        // WHEN - User logs in
        loginController.loginCompletion?(newSession)

        // THEN - Stream returns new session
        wait(for: [newSessionReceived, streamCompleted], timeout: 5)
    }

    func test_showsSessionExpiredDialog() throws {
        let streamPublishes = expectation(description: "New session received")
        let streamCompleted = expectation(description: "Stream completed")

        // WHEN - Asking for the dialog
        LoginAgainViewModel
            .showSessionExpiredDialog(
                owner: "",
                wrongPerson: nil,
                rootViewController: rootViewController,
                router: router
            )
            .sink(
                receiveCompletion: { completion in
                    if case .finished = completion {
                        streamCompleted.fulfill()
                    }
                },
                receiveValue: {
                    streamPublishes.fulfill()
                }
            )
            .store(in: &subscriptions)

        // THEN - Alert is presented
        waitUntil(5) { router.presented is UIAlertController }
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(router.viewControllerCalls.last?.0, alert)
        XCTAssertEqual(router.viewControllerCalls.last?.1, rootViewController)
        XCTAssertEqual(alert.message, "You need to log in again.")
        XCTAssertEqual(alert.title, nil)
        XCTAssertEqual(alert.actions.count, 1)
        let okAction = try XCTUnwrap(alert.actions.first as? AlertAction)
        XCTAssertEqual(okAction.title, "Log In")
        XCTAssertEqual(alert.preferredAction, okAction)
        XCTAssertEqual(okAction.style, .default)

        // WHEN - User taps on OK button
        okAction.handler?(okAction)

        // THEN - Stream finishes
        wait(for: [streamPublishes, streamCompleted], timeout: 5)
    }

    func test_dialog_whenWrongPersonLoggedIn_shouldSayItAndOfferLogout() throws {
        var failure: LoginAgainInteractor.LoginError?
        LoginAgainViewModel
            .showSessionExpiredDialog(
                owner: "name 1",
                wrongPerson: "name 2",
                rootViewController: rootViewController,
                router: router
            )
            .sink(
                receiveCompletion: { completion in
                    if case .failure(let error) = completion { failure = error }
                },
                receiveValue: { _ in }
            )
            .store(in: &subscriptions)

        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, "You logged in as name 2. Log in as name 1 to continue.")
        XCTAssertEqual(alert.actions.map(\.title), ["Log In", "Log out name 1"])

        // WHEN
        let logoutAction = try XCTUnwrap(alert.actions.last as? AlertAction)
        logoutAction.handler?(logoutAction)
        // THEN
        XCTAssertEqual(failure, .canceledByUser)
    }

    func test_dialog_whenThereIsAnotherAccount_shouldOfferToChangeTheUser() throws {
        var failure: LoginAgainInteractor.LoginError?
        for (wrongPerson, titles) in [
            (nil, ["Log In", "Change User"]),
            ("name 2", ["Log In", "Change User", "Log out name 1"])
        ] as [(String?, [String])] {
            LoginAgainViewModel
                .showSessionExpiredDialog(
                    owner: "name 1",
                    wrongPerson: wrongPerson,
                    canChangeUser: true,
                    rootViewController: rootViewController,
                    router: router
                )
                .sink(
                    receiveCompletion: { completion in
                        if case .failure(let error) = completion { failure = error }
                    },
                    receiveValue: { _ in }
                )
                .store(in: &subscriptions)
            let alert = try XCTUnwrap(router.presented as? UIAlertController)
            XCTAssertEqual(alert.actions.map(\.title), titles)
            XCTAssertEqual(alert.preferredAction, alert.actions.first)

            // WHEN
            let changeUser = try XCTUnwrap(alert.actions[1] as? AlertAction)
            changeUser.handler?(changeUser)
            // THEN
            XCTAssertEqual(failure, .changedUser)
        }
    }

    func test_dialog_whenPageCanHoldSomethingNotSent_shouldWarnBeforeTheUserChanges() throws {
        var failure: LoginAgainInteractor.LoginError?
        LoginAgainViewModel
            .showSessionExpiredDialog(
                owner: "name 1",
                wrongPerson: nil,
                canChangeUser: true,
                loss: .unknown,
                rootViewController: rootViewController,
                router: router
            )
            .sink(
                receiveCompletion: { completion in
                    if case .failure(let error) = completion { failure = error }
                },
                receiveValue: { _ in }
            )
            .store(in: &subscriptions)
        let question = try XCTUnwrap(router.presented as? UIAlertController)

        // WHEN
        try tap(1, in: question)
        // THEN
        let warning = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(warning.message, "Anything that you have not sent or saved is lost.")
        XCTAssertEqual(warning.actions.map(\.title), ["Cancel", "Change User"])
        XCTAssertEqual(failure, nil)

        // WHEN the person wants to keep it
        try tap(0, in: warning)
        // THEN the first question is there again, and nothing has closed
        let nextQuestion = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(nextQuestion.actions.map(\.title), ["Log In", "Change User"])
        XCTAssertEqual(failure, nil)
        XCTAssertNil(router.dismissed)

        // WHEN
        try tap(1, in: nextQuestion)
        try tap(1, in: XCTUnwrap(router.presented as? UIAlertController))
        // THEN
        XCTAssertEqual(failure, .changedUser)
    }

    func test_dialog_whenARecordingWouldBeLost_shouldNameIt() throws {
        LoginAgainViewModel
            .showSessionExpiredDialog(
                owner: "name 1",
                wrongPerson: nil,
                canChangeUser: true,
                loss: .recording,
                rootViewController: rootViewController,
                router: router
            )
            .sink(receiveCompletion: { _ in }, receiveValue: { _ in })
            .store(in: &subscriptions)

        try tap(1, in: XCTUnwrap(router.presented as? UIAlertController))

        let warning = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(warning.message, "The recording is not saved. Do you want to change user anyway?")
        XCTAssertEqual(warning.actions.map(\.title), ["Cancel", "Change Anyway"])
    }

    func test_confirmChangeOfUser_whenAnAnswerInADiscussionWouldBeLost_shouldNameIt() throws {
        LoginAgainViewModel.confirmChangeOfUser(losing: .discussion, from: rootViewController, router: router) {}

        let warning = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(warning.message, "Your answer in the discussion is not sent. It can be lost if you change user.")
        XCTAssertEqual(warning.actions.map(\.title), ["Cancel", "Change Anyway"])
    }

    // MARK: - Wait for a discussion

    func test_changeUser_whenAnotherPageOpensDuringTheWait_shouldAskAndLogInAboveIt() throws {
        let discussion = DiscussionPageStub.openInTab(of: window, env: environment, isSlow: true)
        var result: LoginSession?
        LoginAgainViewModel()
            .askUserToLogin(
                host: "https://instructure.com",
                owner: "name 1",
                wrongPerson: nil,
                canChangeUser: true,
                loss: .nothing,
                rootViewController: discussion.tabs,
                router: router
            )
            .sink(receiveCompletion: { _ in }, receiveValue: { result = $0 })
            .store(in: &subscriptions)
        waitUntil(5, shouldFail: true) { router.presented is UIAlertController }

        // WHEN
        try tap(1, in: XCTUnwrap(router.presented as? UIAlertController))
        let otherPage = UIViewController()
        discussion.tabs.present(otherPage, animated: false)
        // THEN nothing has come yet
        XCTAssertEqual(router.viewControllerCalls.count, 1)

        // WHEN
        discussion.webView.giveAnswer()
        // THEN
        let warning = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(warning.message, "Your answer in the discussion is not sent. It can be lost if you change user.")
        XCTAssertEqual(router.lastShownFromVC, otherPage)

        // WHEN the person wants to keep the answer
        try tap(0, in: warning)
        // THEN
        let question = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(question.title, "Log In Again")
        XCTAssertEqual(router.lastShownFromVC, otherPage)

        // WHEN
        try tap(0, in: question)
        // THEN
        waitUntil(5, shouldFail: true) { router.presented is LoginWebViewController }
        XCTAssertEqual(router.lastShownFromVC, otherPage)

        // WHEN
        try XCTUnwrap(router.presented as? LoginWebViewController).loginCompletion?(newSession)
        // THEN
        XCTAssertEqual(result, newSession)
        discussion.tabs.dismiss(animated: false)
    }

    func test_loginPage_whenItClosesWithoutATap_shouldEndWithAnAnswer() {
        let account = environment.currentSession
        for (nextAccount, expected) in [(account, .wentBack), (LoginSession.make(userID: "42"), .accountLeft)] as [(LoginSession?, LoginAgainInteractor.LoginError)] {
            environment.currentSession = account
            var failure: LoginAgainInteractor.LoginError?
            LoginAgainViewModel
                .showLoginWebViewController(host: "some host", owner: "name 1", rootViewController: rootViewController, router: router)
                .sink(
                    receiveCompletion: { completion in
                        if case .failure(let error) = completion { failure = error }
                    },
                    receiveValue: { _ in }
                )
                .store(in: &subscriptions)
            XCTAssertEqual(router.presented is LoginWebViewController, true)

            // WHEN nobody holds the page any more
            environment.currentSession = nextAccount
            autoreleasepool { router.viewControllerCalls.removeAll() }
            // THEN
            waitUntil(5, shouldFail: true) { failure != nil }
            XCTAssertEqual(failure, expected)
        }
    }

    func test_changeUser_whenTheAccountHasLeftDuringTheWait_shouldEndWithoutAQuestion() throws {
        let discussion = DiscussionPageStub.openInTab(of: window, env: environment, isSlow: true)
        var failure: LoginAgainInteractor.LoginError?
        ask { failure = $0 }
        try tap(1, in: XCTUnwrap(router.presented as? UIAlertController))

        environment.currentSession = .make(userID: "42")
        discussion.webView.giveAnswer()

        XCTAssertEqual(failure, .accountLeft)
        XCTAssertEqual(router.viewControllerCalls.count, 1)
    }

    private func ask(failed: @escaping (LoginAgainInteractor.LoginError) -> Void) {
        LoginAgainViewModel
            .showSessionExpiredDialog(
                owner: "name 1",
                wrongPerson: nil,
                canChangeUser: true,
                rootViewController: rootViewController,
                router: router
            )
            .sink(
                receiveCompletion: { completion in
                    if case .failure(let error) = completion { failed(error) }
                },
                receiveValue: { _ in }
            )
            .store(in: &subscriptions)
    }

    private func tap(_ index: Int, in alert: UIAlertController) throws {
        let action = try XCTUnwrap(alert.actions[index] as? AlertAction)
        action.handler?(action)
    }

    func test_loginPage_whenPersonGoesBack_shouldAskAgain() throws {
        var isCompleted = false
        LoginAgainViewModel()
            .askUserToLogin(
                host: "https://instructure.com",
                owner: "name 1",
                wrongPerson: nil,
                canChangeUser: true,
                loss: .nothing,
                rootViewController: rootViewController,
                router: router
            )
            .sink(receiveCompletion: { _ in isCompleted = true }, receiveValue: { _ in })
            .store(in: &subscriptions)
        waitUntil(5, shouldFail: true) { router.presented is UIAlertController }
        let question = try XCTUnwrap(router.presented as? UIAlertController)
        let logIn = try XCTUnwrap(question.actions.first as? AlertAction)
        logIn.handler?(logIn)
        waitUntil(5, shouldFail: true) { router.presented is LoginWebViewController }

        // WHEN
        let page = try XCTUnwrap(router.presented as? LoginWebViewController)
        let cancel = try XCTUnwrap(page.navigationItem.leftBarButtonItem as? UIBarButtonItemWithCompletion)
        XCTAssertEqual(cancel.title, "Cancel")
        cancel.buttonDidTap(sender: cancel)

        // THEN
        XCTAssertEqual(router.dismissed, page)
        // The first question is still the last page of the router until the next one comes.
        waitUntil(5, shouldFail: true) { router.presented is UIAlertController && router.presented !== question }
        let nextQuestion = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertNotEqual(nextQuestion, question)
        XCTAssertEqual(nextQuestion.message, "Log in as name 1 to continue.")
        XCTAssertEqual(nextQuestion.actions.map(\.title), ["Log In", "Change User"])
        XCTAssertEqual(isCompleted, false)
    }

    func test_dialog_whenOneNameIsUnknown_shouldOfferLogoutWithoutName() throws {
        for (owner, wrongPerson) in [("name 1", ""), ("", "name 2")] {
            LoginAgainViewModel
                .showSessionExpiredDialog(
                    owner: owner,
                    wrongPerson: wrongPerson,
                    rootViewController: rootViewController,
                    router: router
                )
                .sink(receiveCompletion: { _ in }, receiveValue: { _ in })
                .store(in: &subscriptions)

            let alert = try XCTUnwrap(router.presented as? UIAlertController)
            XCTAssertEqual(alert.actions.map(\.title), ["Log In", "Log Out"])
        }
    }

    func test_webViewLogin_successful() throws {
        let newSessionReceived = expectation(description: "New session received")
        let streamCompleted = expectation(description: "Stream completed")

        LoginAgainViewModel
            .showLoginWebViewController(
                host: "https://instructure.com",
                owner: "some name",
                rootViewController: rootViewController,
                router: router
            )
            .sink(
                receiveCompletion: { completion in
                    if case .finished = completion {
                        streamCompleted.fulfill()
                    }
                },
                receiveValue: { [newSession] session in
                    XCTAssertEqual(session, newSession)
                    newSessionReceived.fulfill()
                }
            )
            .store(in: &subscriptions)

        // THEN - Login Screen gets presented
        waitUntil(5) { router.presented is LoginWebViewController }
        let loginController = try XCTUnwrap(router.presented as? LoginWebViewController)
        XCTAssertEqual(router.viewControllerCalls.last?.0, loginController)
        XCTAssertEqual(router.viewControllerCalls.last?.1, rootViewController)
        XCTAssertEqual(
            router.viewControllerCalls.last?.2,
            .modal(
                isDismissable: false,
                embedInNav: true,
                addDoneButton: false,
                animated: true
            )
        )

        // WHEN - User logs in
        loginController.loginCompletion?(newSession)

        // THEN - Stream returns new session and dialog dimisses
        wait(for: [newSessionReceived, streamCompleted], timeout: 5)
        XCTAssertEqual(router.dismissed, loginController)
    }

    func test_webViewLogin_canceledByUser() throws {
        let streamFailed = expectation(description: "Stream failed")

        LoginAgainViewModel
            .showLoginWebViewController(
                host: "https://instructure.com",
                owner: "some name",
                rootViewController: rootViewController,
                router: router
            )
            .sink(
                receiveCompletion: { completion in
                    if case .failure(let error) = completion {
                        XCTAssertEqual(error, .canceledByUser)
                        streamFailed.fulfill()
                    }
                },
                receiveValue: { _ in
                    XCTFail("New session shouldn't be received")
                }
            )
            .store(in: &subscriptions)

        // WHEN - User cancels
        waitUntil(5) { router.presented is LoginWebViewController }
        let loginController = try XCTUnwrap(router.presented as? LoginWebViewController)
        let cancelButton = try XCTUnwrap(loginController.navigationItem.rightBarButtonItem as? UIBarButtonItemWithCompletion)
        XCTAssertEqual(cancelButton.title, "Log out some name")
        XCTAssertEqual(cancelButton.customView?.accessibilityLabel, "Log out some name")
        // The page behind the buttons can be a picture.
        XCTAssertEqual(cancelButton.customView?.backgroundColor, .backgroundLightest)
        XCTAssertEqual(loginController.navigationItem.leftBarButtonItem?.customView?.backgroundColor, .backgroundLightest)
        (cancelButton.customView as? UIButton)?.sendActions(for: .primaryActionTriggered)

        wait(for: [streamFailed], timeout: 5)
    }
}
