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

    /// - parameters:
    ///   - canChangeUser: The phone has the account of another person too. Without a way to it, that person would stand before a login that
    ///     only the owner knows.
    func askUserToLogin(
        host: String,
        owner: String,
        wrongPerson: String?,
        canChangeUser: Bool,
        rootViewController: UIViewController,
        router: Router
    ) -> AnyPublisher<LoginSession, LoginAgainInteractor.LoginError> {
        Just(())
            .receive(on: DispatchQueue.main)
            .flatMap {
                Self.showSessionExpiredDialog(
                    owner: owner,
                    wrongPerson: wrongPerson,
                    canChangeUser: canChangeUser,
                    rootViewController: rootViewController,
                    router: router
                )
            }
            .flatMap {
                Self.showLoginWebViewController(host: host, owner: owner, rootViewController: rootViewController, router: router)
            }
            .catch { [self] error -> AnyPublisher<LoginSession, LoginAgainInteractor.LoginError> in
                guard error == .wentBack else { return Fail(error: error).eraseToAnyPublisher() }
                return askUserToLogin(
                    host: host,
                    owner: owner,
                    wrongPerson: wrongPerson,
                    canChangeUser: canChangeUser,
                    rootViewController: rootViewController,
                    router: router
                )
            }
            .eraseToAnyPublisher()
    }

    // MARK: - Private

    /// - parameters:
    ///   - owner: The name of the person who must log in. Several people can have an account on the same phone.
    ///   - wrongPerson: The name of the person who has logged in instead, or nil at the first question.
    internal static func showSessionExpiredDialog(
        owner: String,
        wrongPerson: String?,
        canChangeUser: Bool = false,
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
                let logIn = AlertAction(String(localized: "Log In", bundle: .core), style: .default) { _ in
                    promise(.success)
                }
                alert.addAction(logIn)
                // The main way, so iOS fills it with the colour of the school, see `updateTintAppearance`.
                alert.preferredAction = logIn
                if canChangeUser {
                    alert.addAction(AlertAction(String(localized: "Change User", bundle: .core), style: .default) { _ in
                        promise(.failure(.changedUser))
                    })
                }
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
                wrongPerson.withoutFullStop,
                owner
            )
        }
        return String.localizedStringWithFormat(String(localized: "Log in as %@ to continue.", bundle: .core), owner)
    }

    /// With two names in the text, "Log Out" alone does not say which account leaves the phone.
    private static func logoutTitle(owner: String, wrongPerson: String) -> String {
        logoutTitle(owner: wrongPerson.isEmpty ? "" : owner)
    }

    private static func logoutTitle(owner: String) -> String {
        guard !owner.isEmpty else { return String(localized: "Log Out", bundle: .core) }
        return String.localizedStringWithFormat(String(localized: "Log out %@", bundle: .core), owner)
    }

    /// Red and without a ground, because it takes an account off the phone. A bar button of the system would cut a long name.
    private static func showAsText(_ item: UIBarButtonItemWithCompletion) {
        let label = UILabel()
        label.text = item.title
        label.font = .scaledNamedFont(.semibold16)
        label.textColor = .textDanger
        label.textAlignment = .right
        label.numberOfLines = 2
        label.preferredMaxLayoutWidth = 240
        label.maximumContentSizeCategory = .large

        let button = UIButton(primaryAction: UIAction { [weak item] _ in
            guard let item else { return }
            item.buttonDidTap(sender: item)
        })
        button.accessibilityLabel = item.title
        button.addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: button.topAnchor),
            label.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            label.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        item.customView = button
        if #available(iOS 26, *) { item.hidesSharedBackground = true }
    }

    internal static func showLoginWebViewController(
        host: String,
        owner: String,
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
                    confirmLogout(from: controller) {
                        router.dismiss(controller) {
                            promise(.failure(.canceledByUser))
                        }
                    }
                }
            )
            showAsText(cancelButton)
            controller.navigationItem.rightBarButtonItem = cancelButton
            controller.navigationItem.leftBarButtonItem = UIBarButtonItemWithCompletion(
                title: String(localized: "Cancel", bundle: .core),
                style: .plain,
                actionHandler: { [unowned controller] in
                    router.dismiss(controller) {
                        promise(.failure(.wentBack))
                    }
                }
            )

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
