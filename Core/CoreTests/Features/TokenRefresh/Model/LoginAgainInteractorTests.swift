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
        // The API belongs to another account than the one on the screen.
        let personOnScreen = try XCTUnwrap(AppEnvironment.shared.currentSession)
        let owner = LoginSession.mock(baseURL: personOnScreen.baseURL, userID: "some other id", userName: "some owner")
        api.loginSession = owner
        LoginSession.add(owner)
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
        XCTAssertEqual(mockLoginAgainViewModel.receivedOwner, .init(name: "some owner", isOnScreen: false))
        XCTAssertEqual(mockLoginAgainViewModel.receivedWrongPerson, nil)

        // WHEN the person on the screen logs in
        mockLoginAgainViewModel.mockResultPublisher.send(personOnScreen)
        // THEN
        XCTAssertEqual(result, nil)
        XCTAssertEqual(mockLoginAgainViewModel.receivedOwner, .init(name: "some owner", isOnScreen: false))
        XCTAssertEqual(mockLoginAgainViewModel.receivedWrongPerson, personOnScreen.userName)

        // WHEN the owner logs in
        mockLoginAgainViewModel.mockResultPublisher.send(owner)
        // THEN
        XCTAssertEqual(result, .success(owner))
    }

    func test_login_whenOwnerIsNotOnTheScreen_shouldNotBecomeTheMainAccount() throws {
        let personOnScreen = LoginSession.mock(lastUsedAt: Date.make(year: 2025, month: 9, day: 20), userID: "id 1")
        let owner = LoginSession.mock(
            lastUsedAt: Date.make(year: 2025, month: 9, day: 15),
            userAvatarURL: URL(string: "https://instructure.com/picture"),
            userID: "id 2"
        )
        LoginSession.clearAll()
        LoginSession.add(personOnScreen)
        LoginSession.add(owner)
        AppEnvironment.shared.currentSession = personOnScreen
        api.loginSession = owner
        var result: LoginSession?

        try testee.loginAgainOnExpiredRefreshToken(
            tokenRefreshError: AccessTokenRefreshInteractor.TokenError.expiredRefreshToken,
            api: api
        )
        .sink(receiveCompletion: { _ in }, receiveValue: { result = $0 })
        .store(in: &subscriptions)
        mockLoginAgainViewModel.mockResultPublisher.send(.mock(
            accessToken: "new token",
            expiresAt: Date.make(year: 2025, month: 9, day: 25),
            lastUsedAt: Date.make(year: 2025, month: 9, day: 25),
            refreshToken: "new refresh token",
            userAvatarURL: nil,
            userID: "id 2",
            clientID: "new client id",
            clientSecret: "new client secret"
        ))

        let newLogin = try XCTUnwrap(result)
        XCTAssertEqual(newLogin.accessToken, "new token")
        XCTAssertEqual(newLogin.refreshToken, "new refresh token")
        XCTAssertEqual(newLogin.expiresAt, Date.make(year: 2025, month: 9, day: 25))
        XCTAssertEqual(newLogin.clientID, "new client id")
        XCTAssertEqual(newLogin.clientSecret, "new client secret")
        XCTAssertEqual(newLogin.userAvatarURL, owner.userAvatarURL)
        LoginSession.add(newLogin)
        XCTAssertEqual(LoginSession.mostRecent, personOnScreen)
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
    var receivedOwner: LoginAgainViewModel.Owner?
    var receivedWrongPerson: String?

    override func askUserToLogin(
        host: String,
        owner: Owner,
        wrongPerson: String?,
        rootViewController: UIViewController,
        router: Router
    ) -> AnyPublisher<LoginSession, LoginAgainInteractor.LoginError> {
        receivedRootViewController = rootViewController
        receivedOwner = owner
        receivedWrongPerson = wrongPerson
        return mockResultPublisher.first().eraseToAnyPublisher()
    }
}
