//
// This file is part of Canvas.
// Copyright (C) 2024-present  Instructure, Inc.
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

extension UIAlertController {

    /// Gives the buttons of every question the colour of the school instead of the system's blue, also those of SwiftUI. A button
    /// that deletes or logs out must stay red. iOS decides that, so look at one after a change here.
    static func updateTintAppearance() {
        // The theme can come later than this. So the colour is looked up each time a question is drawn.
        UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = UIColor { traits in
            let color = Brand.shared.primary.resolvedColor(with: traits)
            if #available(iOS 26, *) {
                // Only a filled button has this colour, with white words on it. The words on a plain button are black or white.
                return color.darkenToEnsureContrast(against: .white).resolvedColor(with: traits)
            }
            // No button is filled. The words have this colour, on the ground of the question.
            let ground = UIColor.tertiarySystemBackground.resolvedColor(with: traits)
            return color.ensureContrast(against: ground).resolvedColor(with: traits)
        }
    }

    public static func loginErrorAlert(
        cancelAction: @escaping () -> Void,
        retryAction: @escaping () -> Void
    ) -> UIAlertController {
        let alert = UIAlertController(
            title: String(localized: "Could not connect", bundle: .core),
            message: String(localized: "Your account is still here. Try again, or come back a bit later.", bundle: .core),
            preferredStyle: .alert
        )
        // The same places and colours as in the question to log in again, so that nobody logs out by habit.
        let retry = AlertAction(String(localized: "Retry", bundle: .core), style: .default) { _ in
            retryAction()
        }
        alert.addAction(retry)
        alert.addAction(AlertAction(String(localized: "Log Out", bundle: .core), style: .destructive) { _ in
            cancelAction()
        })
        alert.preferredAction = retry

        return alert
    }

    public static func showLoginErrorAlert(
        env: AppEnvironment = .shared,
        cancelAction: @escaping () -> Void,
        retryAction: @escaping () -> Void
    ) {
        let alert = loginErrorAlert(
            cancelAction: cancelAction,
            retryAction: retryAction
        )

        if let viewController = env.topViewController {
            env.router.show(alert, from: viewController, options: .modal())
        }
    }
}
