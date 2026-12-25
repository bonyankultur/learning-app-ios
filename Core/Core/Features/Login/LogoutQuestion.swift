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

import UIKit

/// Before a logout deletes something that the person has not sent yet, it says so.
public enum LogoutQuestion {

    /// - parameters:
    ///   - logout: Called at once if nothing waits, or when the person wants to log out all the same.
    public static func ask(
        for session: LoginSession,
        env: AppEnvironment = .shared,
        from controller: UIViewController? = nil,
        cancel: @escaping () -> Void = {},
        logout: @escaping () -> Void
    ) {
        guard UnsentWork.exists(of: session, env: env), let controller = controller ?? env.topViewController else { return logout() }

        let alert = UIAlertController(
            title: nil,
            message: String(localized: "You have things that are not sent. They are deleted if you log out.", bundle: .core),
            preferredStyle: .alert
        )
        alert.addAction(AlertAction(String(localized: "Log out anyway", bundle: .core), style: .destructive) { _ in logout() })
        alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel) { _ in cancel() })
        env.router.show(alert, from: controller, options: .modal())
    }
}
