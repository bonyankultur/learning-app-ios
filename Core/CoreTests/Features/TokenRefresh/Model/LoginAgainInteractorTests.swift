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

@testable import Core
import Combine
import UIKit
import XCTest

class LoginAgainInteractorTests: CoreTestCase {
    var mockLoginAgainViewModel: LoginAgainViewModelMock!
    var testee: LoginAgainInteractor!
    var subscriptions = Set<AnyCancellable>()

    override func setUp() {
        super.setUp()

        mockLoginAgainViewModel = LoginAgainViewModelMock()
        testee = LoginAgainInteractor(loginAgainViewModel: mockLoginAgainViewModel)
        XCTAssertNotNil(AppEnvironment.shared.window?.rootViewController)
        XCTAssertNotNil(api.loginSession?.baseURL.host(percentEncoded: false))
    }

    // MARK: - Success Scenario

    func test_publishedNewSession_afterUserLoggedIn() throws {
        let newSession = api.loginSession!.refresh(accessToken: UUID.string, expiresAt: .distantFuture)
        let streamFinished = expectation(description: "Stream finished")

        try testee.loginAgainOnExpiredRefreshToken(
            tokenRefreshError: AccessTokenRefreshInteractor.TokenError.expiredRefreshToken,
            api: api
        )
        .sink(
            receiveCompletion: { completion in
                if case .finished = completion {
                    streamFinished.fulfill()
                }
            },
            receiveValue: { session in
                XCTAssertEqual(session.userID, newSession.userID)
                XCTAssertEqual(session.accessToken, newSession.accessToken)
            }
        )
        .store(in: &subscriptions)

        mockLoginAgainViewModel.mockResultPublisher.send(newSession)

        wait(for: [streamFinished], timeout: 1)
    }

    func test_discoversTopViewController_toPresentLoginAgainViewController() throws {
        let rootViewController = try XCTUnwrap(AppEnvironment.shared.window?.rootViewController)
        let presentedViewController = UIViewController()
        rootViewController.present(presentedViewController, animated: false)
        // All tests share this root view controller.
        defer { rootViewController.dismiss(animated: false) }

        try testee.loginAgainOnExpiredRefreshToken(
            tokenRefreshError: AccessTokenRefreshInteractor.TokenError.expiredRefreshToken,
            api: api
        )
        .ignoreOutput()
        .ignoreFailure()
        .sink()
        .store(in: &subscriptions)

        XCTAssertEqual(mockLoginAgainViewModel.receivedRootViewController, presentedViewController)
        XCTAssertEqual(mockLoginAgainViewModel.receivedLoss, .unknown)
    }

    // MARK: - Failure Scenarios

    func test_reThrowsError_onInvalidHost() {
        api.loginSession = .mock(baseURL: .make())

        XCTAssertThrowsError(
            try testee.loginAgainOnExpiredRefreshToken(
                tokenRefreshError: NSError.internalError(),
                api: api
            )
        ) { error in
            XCTAssertEqual(error as NSError, NSError.internalError())
        }
    }

    func test_reThrowsError_onNoRootViewController() {
        AppEnvironment.shared.window?.rootViewController = nil

        XCTAssertThrowsError(
            try testee.loginAgainOnExpiredRefreshToken(
                tokenRefreshError: NSError.internalError(),
                api: api
            )
        ) { error in
            XCTAssertEqual(error as NSError, NSError.internalError())
        }
    }

    func test_reThrowsError_whenPersonHasLoggedOut() throws {
        LoginSession.remove(try XCTUnwrap(api.loginSession))

        XCTAssertThrowsError(
            try testee.loginAgainOnExpiredRefreshToken(
                tokenRefreshError: AccessTokenRefreshInteractor.TokenError.expiredRefreshToken,
                api: api
            )
        ) { error in
            XCTAssertEqual(error as? AccessTokenRefreshInteractor.TokenError, .expiredRefreshToken)
        }
        XCTAssertNil(mockLoginAgainViewModel.receivedRootViewController)
    }

    func test_reThrowsError_onUnknownError() {
        XCTAssertThrowsError(
            try testee.loginAgainOnExpiredRefreshToken(
                tokenRefreshError: NSError.internalError(),
                api: api
            )
        ) { error in
            XCTAssertEqual(error as NSError, NSError.internalError())
        }
    }

    func test_login_whenWrongPersonLogsIn_shouldAskAgainForTheOwner() throws {
        let owner = LoginSession.mock(userID: "id 1", userName: "some owner")
        let otherPerson = LoginSession.mock(userID: "id 2", userName: "some other name")
        api.loginSession = owner
        LoginSession.add(owner)
        AppEnvironment.shared.currentSession = owner
        var result: Result<LoginSession, LoginAgainInteractor.LoginError>?

        // WHEN
        try testee.loginAgainOnExpiredRefreshToken(
            tokenRefreshError: AccessTokenRefreshInteractor.TokenError.expiredRefreshToken,
            api: api
        )
        .sink(
            receiveCompletion: { completion in
                if case .failure(let error) = completion { result = .failure(error) }
            },
            receiveValue: { result = .success($0) }
        )
        .store(in: &subscriptions)
        // THEN
        XCTAssertEqual(mockLoginAgainViewModel.receivedOwner, "some owner")
        XCTAssertEqual(mockLoginAgainViewModel.receivedWrongPerson, nil)

        // WHEN another person logs in
        mockLoginAgainViewModel.mockResultPublisher.send(otherPerson)
        // THEN
        XCTAssertEqual(result, nil)
        XCTAssertEqual(mockLoginAgainViewModel.receivedOwner, "some owner")
        XCTAssertEqual(mockLoginAgainViewModel.receivedWrongPerson, "some other name")

        // WHEN the owner logs in
        mockLoginAgainViewModel.mockResultPublisher.send(owner)
        // THEN
        XCTAssertEqual(result, .success(owner))
    }

    // MARK: - Another person on the same phone

    func test_login_shouldOfferToChangeTheUserOnlyIfThereIsAnother() throws {
        let owner = LoginSession.mock(userID: "id 1")
        api.loginSession = owner
        AppEnvironment.shared.currentSession = owner
        let ask = { [self] in
            try testee.loginAgainOnExpiredRefreshToken(
                tokenRefreshError: AccessTokenRefreshInteractor.TokenError.expiredRefreshToken,
                api: api
            )
            .sink(receiveCompletion: { _ in }, receiveValue: { _ in })
            .store(in: &subscriptions)
        }
        LoginSession.clearAll()
        LoginSession.add(owner)
        // Another test can leave a page open on the shared root view controller, or a recorder.
        window.rootViewController = UIViewController()
        UnsentRecording.forgetAll()

        // WHEN there is one account, and a child's view of it
        LoginSession.add(owner.childView(of: .make(id: "42")))
        try ask()
        // THEN
        XCTAssertEqual(mockLoginAgainViewModel.receivedCanChangeUser, false)
        XCTAssertEqual(mockLoginAgainViewModel.receivedLoss, .nothing)

        // WHEN there is another one
        LoginSession.add(.mock(userID: "id 2"))
        try ask()
        // THEN
        XCTAssertEqual(mockLoginAgainViewModel.receivedCanChangeUser, true)
    }

    // MARK: - Account in the background

    func test_login_whenSomeoneElseIsOnTheScreen_shouldNotAsk() {
        let personInBackground = LoginSession.mock(userID: "id 1")
        LoginSession.add(personInBackground)
        api.loginSession = personInBackground
        AppEnvironment.shared.currentSession = .mock(userID: "id 2")

        assertRequestFailsWithoutAsking()
        XCTAssertEqual(LoginSession.sessions.contains(personInBackground), true)
    }

    func test_login_whenNobodySeesTheAccount_shouldNotAsk() {
        let env = AppEnvironment()
        env.window = window
        AppEnvironment.shared = env
        let session = LoginSession.mock(userID: "id 1")
        LoginSession.add(session)
        env.userDidLogin(session: session, isSilent: true)
        env.api.loginSession = session

        XCTAssertThrowsError(
            try testee.loginAgainOnExpiredRefreshToken(
                tokenRefreshError: AccessTokenRefreshInteractor.TokenError.expiredRefreshToken,
                api: env.api
            )
        )
        XCTAssertNil(mockLoginAgainViewModel.receivedRootViewController)
    }

    // MARK: - Child's view

    func test_childView_whenItIsOnTheScreen_shouldEndWithoutAsking() throws {
        try openChildView()
        var failure: LoginAgainInteractor.LoginError?

        try testee.loginAgainOnExpiredRefreshToken(
            tokenRefreshError: AccessTokenRefreshInteractor.TokenError.expiredRefreshToken,
            api: api
        )
        .sink(
            receiveCompletion: { completion in
                if case .failure(let error) = completion { failure = error }
            },
            receiveValue: { _ in }
        )
        .store(in: &subscriptions)

        XCTAssertEqual(failure, .loggedInWithDifferentUser)
        XCTAssertNil(mockLoginAgainViewModel.receivedRootViewController)
    }

    func test_childView_whenSomeoneElseIsOnTheScreen_shouldNotEnd() throws {
        try openChildView()
        AppEnvironment.shared.currentSession = .mock(userID: "some other id")

        assertRequestFailsWithoutAsking()
    }

    func test_childView_whenThereIsPageOnTop_shouldNotEnd() throws {
        let rootViewController = try openChildView()
        rootViewController.present(UIViewController(), animated: false)

        assertRequestFailsWithoutAsking()
    }

    @discardableResult
    private func openChildView() throws -> UIViewController {
        let childView = LoginSession.mock(masquerader: URL(string: "https://instructure.com/users/42"))
        api.loginSession = childView
        LoginSession.add(childView)
        AppEnvironment.shared.currentSession = childView
        // Another test can leave a page open on the shared root view controller.
        let rootViewController = UIViewController()
        window.rootViewController = rootViewController
        return rootViewController
    }

    private func assertRequestFailsWithoutAsking(line: UInt = #line) {
        XCTAssertThrowsError(
            try testee.loginAgainOnExpiredRefreshToken(
                tokenRefreshError: AccessTokenRefreshInteractor.TokenError.expiredRefreshToken,
                api: api
            ),
            line: line
        ) { error in
            XCTAssertEqual(error as? AccessTokenRefreshInteractor.TokenError, .expiredRefreshToken, line: line)
        }
        XCTAssertNil(mockLoginAgainViewModel.receivedRootViewController, line: line)
    }

    func test_reThrowsCancelError_whenUserCancelsLogin() throws {
        let streamFailed = expectation(description: "Stream failed")

        try testee.loginAgainOnExpiredRefreshToken(
            tokenRefreshError: AccessTokenRefreshInteractor.TokenError.expiredRefreshToken,
            api: api
        )
        .sink(
            receiveCompletion: { completion in
                if case .failure(let failure) = completion {
                    XCTAssertEqual(failure, .canceledByUser)
                    streamFailed.fulfill()
                }
            },
            receiveValue: { _ in
                XCTFail("There should be no new session")
            }
        )
        .store(in: &subscriptions)

        mockLoginAgainViewModel.mockResultPublisher.send(completion: .failure(.canceledByUser))

        wait(for: [streamFailed], timeout: 1)
    }
}

class LoginAgainViewModelMock: LoginAgainViewModel {
    var mockResultPublisher = PassthroughSubject<LoginSession, LoginAgainInteractor.LoginError>()
    var receivedRootViewController: UIViewController?
    var receivedOwner: String?
    var receivedWrongPerson: String?
    var receivedCanChangeUser: Bool?
    var receivedLoss: UnsentPages.Loss?

    override func askUserToLogin(
        host: String,
        owner: String,
        wrongPerson: String?,
        canChangeUser: Bool,
        loss: UnsentPages.Loss,
        rootViewController: UIViewController,
        router: Router
    ) -> AnyPublisher<LoginSession, LoginAgainInteractor.LoginError> {
        receivedRootViewController = rootViewController
        receivedOwner = owner
        receivedWrongPerson = wrongPerson
        receivedCanChangeUser = canChangeUser
        receivedLoss = loss
        return mockResultPublisher.first().eraseToAnyPublisher()
    }
}
