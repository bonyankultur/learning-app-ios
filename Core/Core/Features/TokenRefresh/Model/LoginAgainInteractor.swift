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
import UIKit

class LoginAgainInteractor {
    enum LoginError: Error {
        case canceledByUser
        case loggedInWithDifferentUser
    }

    private let loginAgainViewModel: LoginAgainViewModel

    init(
        loginAgainViewModel: LoginAgainViewModel = LoginAgainViewModel()
    ) {
        self.loginAgainViewModel = loginAgainViewModel
    }

    func loginAgainOnExpiredRefreshToken(
        tokenRefreshError: Error,
        api: API
    ) throws -> AnyPublisher<LoginSession, LoginError> {
        guard
            let oldSession = api.loginSession,
            let host = oldSession.baseURL.host(percentEncoded: false),
            let rootViewController = AppEnvironment.shared.topViewController,
            tokenRefreshError.isExpiredRefreshTokenError,
            // A person who has logged out must not be asked, and the next person must not see the question.
            LoginSession.sessions.contains(oldSession)
        else {
            throw tokenRefreshError
        }

        // A child's view has no login of its own, so no login could be the right one. It ends, and the parent's own page asks the parent.
        guard oldSession.masquerader == nil else {
            // Without this, the end of a view that nobody sees would change the account on the screen.
            guard oldSession == AppEnvironment.shared.currentSession, !ChildAccessCheck.hasPageOnTop(env: .shared) else {
                throw tokenRefreshError
            }
            return Fail(
                outputType: LoginSession.self,
                failure: LoginError.loggedInWithDifferentUser
            )
            .eraseToAnyPublisher()
        }

        return askToLogin(as: oldSession, afterLoginOf: nil, host: host, rootViewController: rootViewController)
    }

    /// Asks until the right person has logged in, or until the person cancels.
    private func askToLogin(
        as oldSession: LoginSession,
        afterLoginOf wrongPerson: String?,
        host: String,
        rootViewController: UIViewController
    ) -> AnyPublisher<LoginSession, LoginError> {
        loginAgainViewModel.askUserToLogin(
            host: host,
            owner: .init(name: oldSession.userName, isOnScreen: oldSession == AppEnvironment.shared.currentSession),
            wrongPerson: wrongPerson,
            rootViewController: rootViewController,
            router: AppEnvironment.shared.router
        )
        .flatMap { newSession in
            // The API can belong to another saved account than the one on the screen. Its requests must never go out as someone else.
            guard newSession == oldSession else {
                return self.askToLogin(
                    as: oldSession,
                    afterLoginOf: newSession.userName,
                    host: host,
                    rootViewController: rootViewController
                )
            }
            return Just(oldSession.loggedInAgain(with: newSession))
                .setFailureType(to: LoginError.self)
                .eraseToAnyPublisher()
        }
        .eraseToAnyPublisher()
    }
}
