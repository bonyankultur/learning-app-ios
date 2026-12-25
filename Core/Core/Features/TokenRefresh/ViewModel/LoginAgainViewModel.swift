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
            .flatMap { Self.showLoginWebViewController(host: host, rootViewController: rootViewController, router: router) }
            .eraseToAnyPublisher()
    }

    // MARK: - Private

    /// - parameters:
    ///   - owner: The name of the person who must log in. Several people can have an account on the same phone.
    ///   - wrongPerson: The name of the person who has logged in instead, or nil at the first question.
    internal static func showSessionExpiredDialog(
        owner: String,
        wrongPerson: String?,
        rootViewController: UIViewController,
        router: Router
    ) -> AnyPublisher<Void, LoginAgainInteractor.LoginError> {
        Future { promise in
            func ask() {
                let alert = UIAlertController(
                    title: owner.isEmpty ? nil : String(localized: "Log In Again", bundle: .core),
                    message: message(owner: owner, wrongPerson: wrongPerson),
                    preferredStyle: .alert
                )
                alert.addAction(AlertAction(String(localized: "Log In", bundle: .core), style: .default) { _ in
                    promise(.success)
                })
                if let wrongPerson {
                    // Without the right login, the account of the owner leaves the phone.
                    alert.addAction(AlertAction(logoutTitle(owner: owner, wrongPerson: wrongPerson), style: .destructive) { _ in
                        confirmLogout(from: rootViewController, cancel: ask) { promise(.failure(.canceledByUser)) }
                    })
                }
                router.show(alert, from: rootViewController)
            }
            ask()
        }
        .eraseToAnyPublisher()
    }

    /// Only the person on the screen is asked to log in again, so it is their work that a logout would delete.
    private static func confirmLogout(
        from controller: UIViewController,
        cancel: @escaping () -> Void = {},
        logout: @escaping () -> Void
    ) {
        guard let session = AppEnvironment.shared.currentSession else { return logout() }
        LogoutQuestion.ask(for: session, from: controller, cancel: cancel, logout: logout)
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

    /// With two names in the text, "Log Out" alone does not say which account leaves the phone.
    private static func logoutTitle(owner: String, wrongPerson: String) -> String {
        guard !owner.isEmpty, !wrongPerson.isEmpty else { return String(localized: "Log Out", bundle: .core) }
        return String.localizedStringWithFormat(String(localized: "Log out %@", bundle: .core), owner)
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
                // Without a login, the account leaves the phone.
                title: String(localized: "Log Out", bundle: .core),
                actionHandler: { [unowned controller] in
                    confirmLogout(from: controller) {
                        router.dismiss(controller) {
                            promise(.failure(.canceledByUser))
                        }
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
