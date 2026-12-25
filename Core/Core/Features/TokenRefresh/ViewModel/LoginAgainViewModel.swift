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
    /// The person who must log in. Several people can have an account on the same phone.
    struct Owner: Equatable {
        let name: String
        let isOnScreen: Bool
    }

    func askUserToLogin(
        host: String,
        owner: Owner,
        wrongPerson: String?,
        rootViewController: UIViewController,
        router: Router
    ) -> AnyPublisher<LoginSession, LoginAgainInteractor.LoginError> {
        Just(())
            .receive(on: DispatchQueue.main)
            .flatMap {
                Self.showSessionExpiredDialog(
                    owner: owner,
                    wrongPerson: wrongPerson,
                    rootViewController: rootViewController,
                    router: router
                )
            }
            .flatMap { Self.showLoginWebViewController(host: host, owner: owner, rootViewController: rootViewController, router: router) }
            .eraseToAnyPublisher()
    }

    // MARK: - Private

    /// - parameters:
    ///   - wrongPerson: The name of the person who has logged in instead, or nil at the first question.
    internal static func showSessionExpiredDialog(
        owner: Owner,
        wrongPerson: String?,
        rootViewController: UIViewController,
        router: Router
    ) -> AnyPublisher<Void, LoginAgainInteractor.LoginError> {
        Future { promise in
            let alert = UIAlertController(
                title: owner.name.isEmpty ? nil : String(localized: "Log In Again", bundle: .core),
                message: message(owner: owner.name, wrongPerson: wrongPerson),
                preferredStyle: .alert
            )
            alert.addAction(AlertAction(String(localized: "Log In", bundle: .core), style: .default) { _ in
                promise(.success)
            })
            if wrongPerson != nil {
                // Without the right login, the account of the owner leaves the phone.
                alert.addAction(AlertAction(logoutTitle(owner: owner), style: .destructive) { _ in
                    promise(.failure(.canceledByUser))
                })
            }
            router.show(alert, from: rootViewController)
        }
        .eraseToAnyPublisher()
    }

    private static func message(owner: String, wrongPerson: String?) -> String {
        guard !owner.isEmpty else { return String(localized: "You need to log in again.", bundle: .core) }
        if let wrongPerson, !wrongPerson.isEmpty {
            return String.localizedStringWithFormat(
                String(localized: "You logged in as %1$@. Log in as %2$@ to continue.", bundle: .core),
                wrongPerson,
                owner
            )
        }
        return String.localizedStringWithFormat(String(localized: "Log in as %@ to continue.", bundle: .core), owner)
    }

    /// The person on the screen must not think that it is their own account.
    private static func logoutTitle(owner: Owner) -> String {
        guard !owner.isOnScreen, !owner.name.isEmpty else { return String(localized: "Log Out", bundle: .core) }
        return String.localizedStringWithFormat(String(localized: "Log out %@", bundle: .core), owner.name)
    }

    internal static func showLoginWebViewController(
        host: String,
        owner: Owner,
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
                // Without a login, the account leaves the phone.
                title: logoutTitle(owner: owner),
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
