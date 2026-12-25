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
import UIKit

final class SchoolStartViewModel: ObservableObject {

    /// The people who have logged in on this phone, the last one first. A child's view is not a login, so it is not here.
    @Published private(set) var accounts: [LoginSession]

    private let env: AppEnvironment
    private weak var loginDelegate: LoginDelegate?

    init(
        loginDelegate: LoginDelegate?,
        env: AppEnvironment = .shared,
        sessions: Set<LoginSession> = LoginSession.sessions
    ) {
        self.loginDelegate = loginDelegate
        self.env = env
        accounts = sessions
            .filter { $0.masquerader == nil }
            .sorted { $0.lastUsedAt > $1.lastUsedAt }
    }

    func open(_ account: LoginSession) {
        // Without a network the account does not open, and the only way back from there is a logout.
        if OfflineModeAssembly.make().isNetworkOffline() {
            return UIAlertController.showItemNotAvailableInOfflineAlert()
        }
        // Not pushed on the start page: with a way back, the person could choose a second account while the first one opens.
        env.window?.rootViewController = LoadingViewController.create()
        loginDelegate?.userDidLogin(session: account.bumpLastUsedAt())
    }

    func remove(_ account: LoginSession) {
        accounts.removeAll { $0 == account }
        loginDelegate?.userDidLogout(session: account)
    }
}
