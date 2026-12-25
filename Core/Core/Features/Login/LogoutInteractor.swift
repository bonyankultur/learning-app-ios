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

import Combine
import Foundation

/// Ends a login on the server, also one that nobody has used for a while. Nothing is shown: the account is already gone from the phone.
///
/// The key ends last, because the server needs it to take the phone off the person's push.
public final class LogoutInteractor {

    private let api: API
    private let accessTokenRefreshInteractor = AccessTokenRefreshInteractor()
    private var hasAskedForNewKey = false
    private var subscription: AnyCancellable?

    public init(session: LoginSession) {
        api = API(session)
    }

    /// - parameters:
    ///   - pushToken: The phone's address for push, if it has one.
    public func logout(pushToken: Data?) {
        guard let pushToken else { return endLogin() }
        // A person who never had push gets 404 here. Then there is nothing to take away.
        send(DeletePushChannelRequest(pushToken: pushToken)) { self.endLogin() }
    }

    private func endLogin() {
        send(DeleteLoginOAuthRequest()) {}
    }

    /// A key lives for an hour, so a saved account often has an old one. The usual way to a new key can open the login page,
    /// and that would be wrong here. If the server gives no new key, the login has already ended.
    private func send(_ request: some APIRequestable, then next: @escaping () -> Void) {
        api.makeRequest(request, refreshToken: false) { _, response, _ in
            guard response?.isUnauthorized == true, !self.hasAskedForNewKey else { return next() }
            self.hasAskedForNewKey = true
            self.subscription = self.accessTokenRefreshInteractor
                .refreshAccessToken(api: self.api)
                .sink(
                    receiveCompletion: { _ in },
                    receiveValue: { session in
                        self.api.loginSession = session
                        self.send(request, then: next)
                    }
                )
        }
    }
}
