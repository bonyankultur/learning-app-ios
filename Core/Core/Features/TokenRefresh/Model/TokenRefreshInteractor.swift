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
import CombineSchedulers
import Foundation

class TokenRefreshInteractor {
    enum RefusalResult {
        /// There is nothing to renew.
        case nobodyLoggedIn
        /// Another request got a new token while this one was on its way.
        case alreadyRenewed
        /// The request is sent again when the renewal has ended.
        case waiting
    }

    private unowned let api: API
    private let waitingRequestsQueue = OperationQueue()
    private let loginAgainInteractor: LoginAgainInteractor
    private let accessTokenRefreshInteractor: AccessTokenRefreshInteractor
    private let mainThread: AnySchedulerOf<DispatchQueue>
    private let synchronizer = DispatchQueue(
        label: "TokenRefreshInteractor.synchronizer",
        target: .global(qos: .userInitiated)
    )
    private var subscriptions = Set<AnyCancellable>()
    private var refreshingToken = false
    /// The server has refused the login itself, and nobody has logged in again since.
    private var isLoginRefused = false

    // MARK: - Public Interface

    init(
        api: API,
        accessTokenRefreshInteractor: AccessTokenRefreshInteractor = AccessTokenRefreshInteractor(),
        loginAgainInteractor: LoginAgainInteractor = LoginAgainInteractor(),
        mainThread: AnySchedulerOf<DispatchQueue> = .main
    ) {
        self.api = api
        self.accessTokenRefreshInteractor = accessTokenRefreshInteractor
        self.waitingRequestsQueue.isSuspended = true
        self.loginAgainInteractor = loginAgainInteractor
        self.mainThread = mainThread
    }

    func isTokenRefreshInProgress() -> Bool {
        synchronizer.sync { refreshingToken }
    }

    /// True if this answer is a refusal because the person must log in again. The server has not taken the request then.
    func isStoppedByLogin(_ response: URLResponse?) -> Bool {
        response?.isUnauthorized == true && synchronizer.sync { isLoginRefused }
    }

    func addRequestWaitingForToken(_ request: @escaping () -> Void) {
        waitingRequestsQueue.addOperation(request)
    }

    /// Asks and adds in one step. In two steps the renewal could end between them, and the request would wait until the next one.
    /// - returns: False if no renewal is running. Then nothing waits, and the request can be sent now.
    func waitForRunningRefresh(_ request: @escaping () -> Void) -> Bool {
        synchronizer.sync {
            guard refreshingToken else { return false }
            addRequestWaitingForToken(request)
            return true
        }
    }

    /// For a request that the server refused. A renewal starts only if the refused token is still the newest one: the server ends a
    /// token as soon as there is a newer one, so one more renewal would refuse the requests that already use the new token.
    ///
    /// All is decided in one step, because the end of a renewal writes the new token in the same queue.
    func refreshToken(replacing refusedToken: String?, thenSend request: @escaping () -> Void) -> RefusalResult {
        var sessionToRenew: LoginSession?
        let result = synchronizer.sync { () -> RefusalResult in
            guard let session = api.loginSession else { return .nobodyLoggedIn }
            if !refreshingToken {
                guard session.accessToken == refusedToken else { return .alreadyRenewed }
                refreshingToken = true
                sessionToRenew = session
            }
            addRequestWaitingForToken(request)
            return .waiting
        }
        if let sessionToRenew {
            startRefresh(oldLoginSession: sessionToRenew)
        }
        return result
    }

    // MARK: - Private Methods

    private func startRefresh(oldLoginSession: LoginSession) {
        unowned let uself = self

        Just(())
            .flatMap { uself.accessTokenRefreshInteractor.refreshAccessToken(api: uself.api) }
            .receive(on: mainThread)
            .tryCatch { error in
                // Before the question, because the app can be closed while it is open. An account in the background gets no question.
                if error.isExpiredRefreshTokenError { LoginSession.markAsEnded(oldLoginSession) }
                return try uself.loginAgainInteractor.loginAgainOnExpiredRefreshToken(tokenRefreshError: error, api: uself.api)
            }
            .receive(on: synchronizer)
            .sink(receiveCompletion: { completion in
                defer { uself.refreshingToken = false }

                switch completion {
                case .finished:
                    uself.isLoginRefused = false
                    uself.releaseWaitingRequests()
                case .failure(let error):
                    switch error {
                    case LoginAgainInteractor.LoginError.canceledByUser, LoginAgainInteractor.LoginError.loggedInWithDifferentUser:
                        uself.cancelWaitingRequests()
                        uself.logoutUser(oldSession: oldLoginSession)
                    case LoginAgainInteractor.LoginError.changedUser:
                        // The requests go out once more with the old token of this account, so that each caller gets the refusal. What
                        // the person has not sent stays, and it knows that only the login was missing.
                        uself.isLoginRefused = true
                        uself.changeUserAfterWaitingRequests()
                    case LoginAgainInteractor.LoginError.accountLeft:
                        // The same, but the user has changed already.
                        uself.isLoginRefused = true
                        uself.releaseWaitingRequests()
                    default:
                        uself.isLoginRefused = error.isExpiredRefreshTokenError
                        uself.releaseWaitingRequests()
                    }
                }
            }, receiveValue: { newSession in
                uself.handleNewLoginSessionReceived(newSession, oldSession: oldLoginSession)
            })
            .store(in: &subscriptions)
    }

    private func handleNewLoginSessionReceived(
        _ newSession: LoginSession,
        oldSession: LoginSession
    ) {
        api.loginSession = newSession

        // The person can have logged out during the renewal, and perhaps logged in again since. An old login must not come back then,
        // and must not replace the new one. Each login has a refresh token of its own.
        let isSameLogin = { (session: LoginSession?) in
            session == oldSession && session?.refreshToken == oldSession.refreshToken
        }
        if LoginSession.sessions.contains(where: { isSameLogin($0) }) {
            LoginSession.add(newSession)
        }
        if isSameLogin(AppEnvironment.shared.currentSession) {
            AppEnvironment.shared.currentSession = newSession
        }
    }

    private func logoutUser(oldSession: LoginSession) {
        mainThread.schedule {
            AppEnvironment.shared.loginDelegate?.userDidLogout(session: oldSession)
        }
    }

    /// The start page takes the place of `api`, and requests that wait would go away with it, without an answer to their callers.
    private func changeUserAfterWaitingRequests() {
        releaseWaitingRequests { [api, mainThread] in
            mainThread.schedule {
                withExtendedLifetime(api) {
                    AppEnvironment.shared.loginDelegate?.changeUser()
                }
            }
        }
    }

    /// - parameters:
    ///   - completion: Called when all of them have gone out. Their answers come later.
    private func releaseWaitingRequests(completion: (() -> Void)? = nil) {
        waitingRequestsQueue.isSuspended = false
        if let completion {
            waitingRequestsQueue.addBarrierBlock(completion)
        }
        waitingRequestsQueue.addOperation { [weak waitingRequestsQueue] in
            waitingRequestsQueue?.isSuspended = true
        }
    }

    private func cancelWaitingRequests() {
        waitingRequestsQueue.cancelAllOperations()
        // This is because canceled tasks are not removed from the queue.
        releaseWaitingRequests()
    }
}
