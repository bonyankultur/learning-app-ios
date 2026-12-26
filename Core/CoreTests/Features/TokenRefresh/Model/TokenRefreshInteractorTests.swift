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
import XCTest
import TestsFoundation

class TokenRefreshInteractorTests: CoreTestCase {
    var mockAccessTokenRefreshInteractor: MockAccessTokenRefreshInteractor!
    var mockLoginAgainInteractor: MockLoginAgainInteractor!
    var testee: TokenRefreshInteractor!

    let refreshedSession = LoginSession.mock(accessToken: "newAccessToken", refreshToken: "newRefreshToken")
    let expiredSession = LoginSession.mock(accessToken: "oldAccessToken", refreshToken: "oldRefreshToken")

    override func setUp() {
        super.setUp()
        mockAccessTokenRefreshInteractor = MockAccessTokenRefreshInteractor()
        mockLoginAgainInteractor = MockLoginAgainInteractor()
        testee = TokenRefreshInteractor(
            api: api,
            accessTokenRefreshInteractor: mockAccessTokenRefreshInteractor,
            loginAgainInteractor: mockLoginAgainInteractor,
            mainThread: DispatchQueue.immediate.eraseToAnyScheduler()
        )
        api.loginSession = expiredSession
        AppEnvironment.shared.currentSession = expiredSession
    }

    // MARK: - Success Scenarios

    func test_accessTokenRenewalSucceeds() {
        // WHEN
        startRefresh()
        mockAccessTokenRefreshInteractor.mockResultPublisher.send(refreshedSession)

        // THEN
        waitUntil(1, shouldFail: true) { !testee.isTokenRefreshInProgress() }
        XCTAssertEqual(api.loginSession?.accessToken, refreshedSession.accessToken)
        XCTAssertEqual(AppEnvironment.shared.currentSession?.accessToken, refreshedSession.accessToken)
    }

    func test_refreshesRefreshToken_whenItExpired() {
        // WHEN
        startRefresh()
        mockAccessTokenRefreshInteractor.mockResultPublisher.send(completion: .failure(.expiredRefreshToken))
        mockLoginAgainInteractor.mockResultPublisher.send(refreshedSession)

        // THEN
        waitUntil(1, shouldFail: true) { !testee.isTokenRefreshInProgress() }
        XCTAssertEqual(api.loginSession?.accessToken, refreshedSession.accessToken)
        XCTAssertEqual(api.loginSession?.refreshToken, refreshedSession.refreshToken)
        XCTAssertEqual(AppEnvironment.shared.currentSession?.accessToken, refreshedSession.accessToken)
        XCTAssertEqual(AppEnvironment.shared.currentSession?.refreshToken, refreshedSession.refreshToken)
    }

    func test_executesQueuedRequests_whenAccessTokenRefreshSucceeds() {
        let queuedRequest = expectation(description: "Request should be canceled")
        testee.addRequestWaitingForToken {
            queuedRequest.fulfill()
        }

        // WHEN
        startRefresh()
        mockAccessTokenRefreshInteractor.mockResultPublisher.send(refreshedSession)

        // THEN
        waitForExpectations(timeout: 1)
    }

    func test_executesQueuedRequests_whenRefreshTokenRefreshSucceeds() {
        let queuedRequest = expectation(description: "Request should be canceled")
        testee.addRequestWaitingForToken {
            queuedRequest.fulfill()
        }

        // WHEN
        startRefresh()
        mockAccessTokenRefreshInteractor.mockResultPublisher.send(completion: .failure(.expiredRefreshToken))
        mockLoginAgainInteractor.mockResultPublisher.send(refreshedSession)

        // THEN
        waitForExpectations(timeout: 1)
    }

    func test_refreshToken_whenItIsAlreadyRunning_shouldNotStartAgain() {
        // WHEN
        var result = testee.refreshToken(replacing: expiredSession.accessToken) {}
        // THEN
        XCTAssertEqual(result, .waiting)

        // WHEN
        result = testee.refreshToken(replacing: expiredSession.accessToken) {}
        // THEN
        XCTAssertEqual(result, .waiting)
        XCTAssertEqual(mockAccessTokenRefreshInteractor.refreshCount, 1)
    }

    func test_refreshToken_whenThereIsNothingToRenew_shouldNotStart() {
        // WHEN another request has renewed the refused token
        api.loginSession = refreshedSession
        var result = testee.refreshToken(replacing: expiredSession.accessToken) { XCTFail("Nothing should wait") }
        // THEN
        XCTAssertEqual(result, .alreadyRenewed)

        // WHEN
        api.loginSession = nil
        result = testee.refreshToken(replacing: expiredSession.accessToken) { XCTFail("Nothing should wait") }
        // THEN
        XCTAssertEqual(result, .nobodyLoggedIn)

        XCTAssertEqual(mockAccessTokenRefreshInteractor.refreshCount, 0)
        XCTAssertEqual(testee.isTokenRefreshInProgress(), false)
    }

    func test_waitForRunningRefresh() {
        // WHEN no renewal is running
        var isWaiting = testee.waitForRunningRefresh { XCTFail("Nothing should wait") }
        // THEN
        XCTAssertEqual(isWaiting, false)

        // WHEN one is running
        let queuedRequest = expectation(description: "Request should be sent")
        startRefresh()
        isWaiting = testee.waitForRunningRefresh { queuedRequest.fulfill() }
        // THEN
        XCTAssertEqual(isWaiting, true)
        mockAccessTokenRefreshInteractor.mockResultPublisher.send(refreshedSession)
        waitForExpectations(timeout: 10)

        // WHEN it has ended
        waitUntil(10, shouldFail: true) { !testee.isTokenRefreshInProgress() }
        isWaiting = testee.waitForRunningRefresh { XCTFail("Nothing should wait") }
        // THEN
        XCTAssertEqual(isWaiting, false)
    }

    // MARK: - Saved logins

    func test_savedLogin_whenItIsStillThere_shouldGetTheNewToken() {
        LoginSession.clearAll()
        LoginSession.add(expiredSession)

        refresh()

        XCTAssertEqual(LoginSession.sessions.map(\.accessToken), [refreshedSession.accessToken])
    }

    func test_savedLogin_whenPersonLoggedOutDuringTheRefresh_shouldNotComeBack() {
        LoginSession.clearAll()
        AppEnvironment.shared.currentSession = nil

        refresh()

        XCTAssertEqual(LoginSession.sessions, [])
        XCTAssertEqual(AppEnvironment.shared.currentSession, nil)
    }

    func test_savedLogin_whenPersonLoggedOutAndInAgainDuringTheRefresh_shouldStay() {
        let newLogin = LoginSession.mock(accessToken: "another access token", refreshToken: "another refresh token")
        LoginSession.clearAll()
        LoginSession.add(newLogin)
        AppEnvironment.shared.currentSession = newLogin

        refresh()

        XCTAssertEqual(LoginSession.sessions.map(\.accessToken), [newLogin.accessToken])
        XCTAssertEqual(AppEnvironment.shared.currentSession?.accessToken, newLogin.accessToken)
    }

    // MARK: - Several accounts on the phone

    func test_wrongLogin_shouldSendNothingAndLeaveTheSavedAccountOfThatPersonAsItWas() {
        let loginAgainViewModel = askWithRealQuestion()
        AppEnvironment.shared.currentSession = expiredSession
        let sentTokens = failRefresh()

        // WHEN another person logs in than the owner of the request
        loginAgainViewModel.mockResultPublisher.send(.mock(accessToken: "token 2", refreshToken: "refresh token 2", userID: "id 1"))
        RunLoop.current.run(until: Date() + 0.3)
        // THEN
        XCTAssertEqual(testee.isTokenRefreshInProgress(), true)
        XCTAssertEqual(sentTokens(), [])
        XCTAssertEqual(api.loginSession?.accessToken, expiredSession.accessToken)
        XCTAssertEqual(savedTokens, ["token 1 refresh token 1", "oldAccessToken oldRefreshToken"])

        // WHEN the owner logs in
        loginAgainViewModel.mockResultPublisher.send(refreshedSession)
        waitUntil(10, shouldFail: true) { !testee.isTokenRefreshInProgress() && !sentTokens().isEmpty }
        // THEN
        XCTAssertEqual(sentTokens(), ["newAccessToken"])
        XCTAssertEqual(savedTokens, ["token 1 refresh token 1", "newAccessToken newRefreshToken"])
    }

    func test_refusedLogin_whenAnotherPersonIsOnTheScreen_shouldChangeNothing() {
        let loginAgainViewModel = askWithRealQuestion()
        AppEnvironment.shared.currentSession = otherAccount
        login.session = otherAccount

        let sentTokens = failRefresh()
        waitUntil(10, shouldFail: true) { !testee.isTokenRefreshInProgress() && !sentTokens().isEmpty }

        // The request goes out once more with the old token, so that its caller gets the refusal.
        XCTAssertEqual(sentTokens(), ["oldAccessToken"])
        XCTAssertNil(loginAgainViewModel.receivedRootViewController)
        XCTAssertEqual(savedTokens, ["token 1 refresh token 1", "oldAccessToken oldRefreshToken"])
        XCTAssertEqual(AppEnvironment.shared.currentSession, otherAccount)
        XCTAssertEqual(login.session, otherAccount)
    }

    func test_mark_whenServerHasEndedTheLogin_shouldBeThereBeforeTheQuestionIsAnswered() {
        let loginAgainViewModel = askWithRealQuestion()
        AppEnvironment.shared.currentSession = expiredSession

        // WHEN
        _ = failRefresh()
        // THEN
        XCTAssertEqual(testee.isTokenRefreshInProgress(), true)
        XCTAssertEqual(savedMark(of: expiredSession), true)
        XCTAssertEqual(savedMark(of: otherAccount), nil)

        // WHEN the person logs in
        loginAgainViewModel.mockResultPublisher.send(refreshedSession)
        waitUntil(10, shouldFail: true) { !testee.isTokenRefreshInProgress() }
        // THEN
        XCTAssertEqual(savedMark(of: expiredSession), nil)
    }

    func test_mark_whenAccountIsNotOnTheScreen_shouldBeThere() {
        _ = askWithRealQuestion()
        AppEnvironment.shared.currentSession = otherAccount

        _ = failRefresh()
        waitUntil(10, shouldFail: true) { !testee.isTokenRefreshInProgress() }

        XCTAssertEqual(savedMark(of: expiredSession), true)
        XCTAssertEqual(savedMark(of: otherAccount), nil)
    }

    func test_mark_whenRenewalFailsForAnotherReason_shouldNotBeThere() {
        _ = askWithRealQuestion()

        startRefresh()
        mockAccessTokenRefreshInteractor.mockResultPublisher.send(completion: .failure(.unknownError))
        waitUntil(10, shouldFail: true) { !testee.isTokenRefreshInProgress() }

        XCTAssertEqual(savedMark(of: expiredSession), nil)
    }

    // MARK: - Another person takes the phone

    func test_changeUser_shouldAnswerTheRequestsAndKeepTheAccount() throws {
        let loginAgainViewModel = askWithRealQuestion()
        AppEnvironment.shared.currentSession = expiredSession
        login.session = expiredSession
        let sentTokens = failRefresh()
        XCTAssertEqual(loginAgainViewModel.receivedCanChangeUser, true)
        XCTAssertEqual(sentTokens(), [])

        // WHEN
        loginAgainViewModel.mockResultPublisher.send(completion: .failure(.changedUser))
        waitUntil(10, shouldFail: true) { login.userChanged }

        // THEN each request has gone out before the start page comes, and only with the old token of its own account
        XCTAssertEqual(sentTokens(), ["oldAccessToken"])
        XCTAssertEqual(testee.isTokenRefreshInProgress(), false)
        // Nobody is logged out, and the list says who must log in again
        XCTAssertEqual(login.session, expiredSession)
        XCTAssertEqual(savedTokens, ["token 1 refresh token 1", "oldAccessToken oldRefreshToken"])
        XCTAssertEqual(savedMark(of: expiredSession), true)
        // What was not sent knows that only the login was missing
        let refusal = HTTPURLResponse(url: .make(), statusCode: 401, httpVersion: nil, headerFields: nil)
        XCTAssertEqual(testee.isStoppedByLogin(refusal), true)
    }

    func test_changeUser_whenOldRequestIsRefusedLater_shouldNotAskAgain() {
        let loginAgainViewModel = askWithRealQuestion()
        AppEnvironment.shared.currentSession = expiredSession
        _ = failRefresh()
        loginAgainViewModel.mockResultPublisher.send(completion: .failure(.changedUser))
        waitUntil(10, shouldFail: true) { login.userChanged }
        loginAgainViewModel.receivedRootViewController = nil

        // WHEN nobody is logged in, and then another person
        for session in [nil, otherAccount] {
            AppEnvironment.shared.currentSession = session
            let sentTokens = failRefresh()
            waitUntil(10, shouldFail: true) { !testee.isTokenRefreshInProgress() && !sentTokens().isEmpty }
            // THEN
            XCTAssertNil(loginAgainViewModel.receivedRootViewController)
            XCTAssertEqual(sentTokens(), ["oldAccessToken"])
        }
    }

    func test_accountLeft_shouldAnswerTheRequestsAndChangeNothingElse() {
        let loginAgainViewModel = askWithRealQuestion()
        AppEnvironment.shared.currentSession = expiredSession
        login.session = otherAccount
        let sentTokens = failRefresh()

        loginAgainViewModel.mockResultPublisher.send(completion: .failure(.accountLeft))
        waitUntil(10, shouldFail: true) { !testee.isTokenRefreshInProgress() && !sentTokens().isEmpty }

        XCTAssertEqual(sentTokens(), ["oldAccessToken"])
        // What was not sent goes out by itself after the next login
        let refusal = HTTPURLResponse(url: .make(), statusCode: 401, httpVersion: nil, headerFields: nil)
        XCTAssertEqual(testee.isStoppedByLogin(refusal), true)
        XCTAssertEqual(login.userChanged, false)
        XCTAssertEqual(login.session, otherAccount)
        XCTAssertEqual(savedTokens, ["token 1 refresh token 1", "oldAccessToken oldRefreshToken"])
    }

    func test_mark_shouldStandInTheListAlsoAfterANewStart() {
        _ = askWithRealQuestion()
        AppEnvironment.shared.currentSession = expiredSession
        _ = failRefresh()

        // WHEN the app starts again and opens the account
        LoginSession.sessions.first { $0 == expiredSession }.map { LoginSession.add($0.bumpLastUsedAt()) }
        let startPage = SchoolStartViewModel(loginDelegate: login)

        // THEN
        XCTAssertEqual(startPage.accounts.map { AccountRow(session: $0) {}.loginLine }, ["Log In Again", nil])
        XCTAssertEqual(startPage.accounts.first, expiredSession)
    }

    private func savedMark(of account: LoginSession) -> Bool? {
        LoginSession.sessions.first { $0 == account }?.needsLogin
    }

    private let otherAccount = LoginSession.mock(accessToken: "token 1", refreshToken: "refresh token 1", userID: "id 1")

    private func askWithRealQuestion() -> LoginAgainViewModelMock {
        let loginAgainViewModel = LoginAgainViewModelMock()
        testee = TokenRefreshInteractor(
            api: api,
            accessTokenRefreshInteractor: mockAccessTokenRefreshInteractor,
            loginAgainInteractor: LoginAgainInteractor(loginAgainViewModel: loginAgainViewModel),
            mainThread: DispatchQueue.immediate.eraseToAnyScheduler()
        )
        LoginSession.clearAll()
        LoginSession.add(otherAccount)
        LoginSession.add(expiredSession)
        return loginAgainViewModel
    }

    /// - returns: The tokens that the waiting request was sent with.
    private func failRefresh() -> () -> [String?] {
        let lock = NSLock()
        var tokens: [String?] = []
        XCTAssertEqual(
            testee.refreshToken(replacing: expiredSession.accessToken) { [api] in
                lock.withLock { tokens.append(api.loginSession?.accessToken) }
            },
            .waiting
        )
        mockAccessTokenRefreshInteractor.mockResultPublisher.send(completion: .failure(.expiredRefreshToken))
        return { lock.withLock { tokens } }
    }

    private var savedTokens: Set<String> {
        Set(LoginSession.sessions.map { "\($0.accessToken ?? "") \($0.refreshToken ?? "")" })
    }

    // MARK: - Failure Scenarios

    func test_logout_whenUserCancelsReLogin() {
        let queuedRequest = expectation(description: "Request should be canceled")
        queuedRequest.isInverted = true
        testee.addRequestWaitingForToken {
            queuedRequest.fulfill()
        }
        login.session = expiredSession

        // WHEN
        startRefresh()
        mockAccessTokenRefreshInteractor.mockResultPublisher.send(completion: .failure(.expiredRefreshToken))
        mockLoginAgainInteractor.mockResultPublisher.send(completion: .failure(.canceledByUser))

        // THEN
        waitForExpectations(timeout: 1)
        XCTAssertNil(login.session)
    }

    func test_logout_whenUserLogsInWithDifferentUser() {
        let queuedRequest = expectation(description: "Request should be canceled")
        queuedRequest.isInverted = true
        testee.addRequestWaitingForToken {
            queuedRequest.fulfill()
        }
        login.session = expiredSession

        // WHEN
        startRefresh()
        mockAccessTokenRefreshInteractor.mockResultPublisher.send(completion: .failure(.expiredRefreshToken))
        mockLoginAgainInteractor.mockResultPublisher.send(completion: .failure(.loggedInWithDifferentUser))

        // THEN
        waitForExpectations(timeout: 1)
        XCTAssertNil(login.session)
    }

    func test_releasesQueuedRequests_onNetworkFailure() {
        let queuedRequest = expectation(description: "Request should be canceled")
        testee.addRequestWaitingForToken {
            queuedRequest.fulfill()
        }

        // WHEN
        startRefresh()
        mockLoginAgainInteractor.mockedThrownError = NSError.internalError()
        mockAccessTokenRefreshInteractor.mockResultPublisher.send(completion: .failure(.unknownError))

        // THEN
        waitForExpectations(timeout: 1)
    }

    // MARK: - Private helpers

    private func refresh() {
        startRefresh()
        mockAccessTokenRefreshInteractor.mockResultPublisher.send(refreshedSession)
        waitUntil(10, shouldFail: true) { !testee.isTokenRefreshInProgress() }
    }

    private func startRefresh() {
        XCTAssertEqual(testee.refreshToken(replacing: expiredSession.accessToken) {}, .waiting)
    }
}

class MockAccessTokenRefreshInteractor: AccessTokenRefreshInteractor {
    var mockResultPublisher = PassthroughSubject<LoginSession, TokenError>()

    private(set) var refreshCount = 0

    override func refreshAccessToken(api: API) -> AnyPublisher<LoginSession, TokenError> {
        refreshCount += 1
        return mockResultPublisher
            .first()
            .eraseToAnyPublisher()
    }
}

class MockLoginAgainInteractor: LoginAgainInteractor {
    var mockResultPublisher = PassthroughSubject<LoginSession, LoginAgainInteractor.LoginError>()
    var mockedThrownError: Error?

    override func loginAgainOnExpiredRefreshToken(
        tokenRefreshError: Error,
        api: API
    ) throws -> AnyPublisher<LoginSession, LoginAgainInteractor.LoginError> {
        if let mockedThrownError {
            throw mockedThrownError
        }
        return mockResultPublisher.first().eraseToAnyPublisher()
    }
}
