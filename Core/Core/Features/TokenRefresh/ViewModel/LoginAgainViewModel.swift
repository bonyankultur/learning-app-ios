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

class LoginAgainViewModel {

    func askUserToLogin(
        host: String,
        owner: String,
        rootViewController: UIViewController,
        router: Router
    ) -> AnyPublisher<LoginSession, LoginAgainInteractor.LoginError> {
        Just(())
            .receive(on: DispatchQueue.main)
            .flatMap { Self.showSessionExpiredDialog(owner: owner, rootViewController: rootViewController, router: router) }
            .flatMap { Self.showLoginWebViewController(host: host, rootViewController: rootViewController, router: router) }
            .eraseToAnyPublisher()
    }

    // MARK: - Private

    /// - parameters:
    ///   - owner: The name of the person who must log in. Several people can have an account on the same phone.
    internal static func showSessionExpiredDialog(
        owner: String,
        rootViewController: UIViewController,
        router: Router
    ) -> AnyPublisher<Void, Never> {
        Future { promise in
            let alert = UIAlertController(
                title: owner.isEmpty ? nil : String(localized: "Log In Again", bundle: .core),
                message: message(owner: owner),
                preferredStyle: .alert
            )
            alert.addAction(AlertAction(String(localized: "Log In", bundle: .core), style: .default) { _ in
                promise(.success)
            })
            router.show(alert, from: rootViewController)
        }
        .eraseToAnyPublisher()
    }

    private static func message(owner: String) -> String {
        guard !owner.isEmpty else { return String(localized: "You need to log in again.", bundle: .core) }
        return String.localizedStringWithFormat(String(localized: "Log in as %@ to continue.", bundle: .core), owner)
    }

    internal static func showLoginWebViewController(
        host: String,
        rootViewController: UIViewController,
        router: Router
    ) -> AnyPublisher<LoginSession, LoginAgainInteractor.LoginError> {
        Future { promise in
            let controller = LoginWebViewController.create(loginDelegate: nil, method: .normalLogin)
            controller.loginCompletion = { [unowned controller] newSession in
                router.dismiss(controller) {
                    promise(.success(newSession))
                }
            }
            let cancelButton = UIBarButtonItemWithCompletion(
                title: String(localized: "Cancel", bundle: .core),
                actionHandler: { [unowned controller] in
                    router.dismiss(controller) {
                        promise(.failure(.canceledByUser))
                    }
                }
            )
            controller.navigationItem.rightBarButtonItem = cancelButton

            router.show(
                controller,
                from: rootViewController,
                options: .modal(
                    isDismissable: false,
                    embedInNav: true,
                    addDoneButton: false,
                    animated: true
                ),
                analyticsRoute: "/login/weblogin"
            )
        }
        .eraseToAnyPublisher()
    }
}
