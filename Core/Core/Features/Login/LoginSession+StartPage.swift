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

import Foundation

/// "Log in with another account" and "Log Out" lead to the start page. The app then also starts there the next time, so that
/// the next person with the phone does not land in an account by themselves. It ends when somebody opens an account or logs in.
extension LoginSession {

    static let startPageKey = "LoginSession.startsWithStartPage"

    public static var startsWithStartPage: Bool {
        get { UserDefaults.standard.bool(forKey: startPageKey) }
        set { UserDefaults.standard.set(newValue, forKey: startPageKey) }
    }

    /// The account that opens when the app starts, or nil for the start page.
    public static var openedAtStart: LoginSession? {
        startsWithStartPage ? nil : mostRecent
    }

    /// The people who have logged in on this phone, the last one first. A child's view is not a login, so it is not here.
    public static func savedAccounts(in sessions: Set<LoginSession> = LoginSession.sessions) -> [LoginSession] {
        sessions
            .filter { $0.masquerader == nil }
            .sorted { $0.lastUsedAt > $1.lastUsedAt }
    }
}
