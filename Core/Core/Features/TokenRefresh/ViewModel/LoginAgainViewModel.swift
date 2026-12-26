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
    ///   - loss: What the pages under the question do not keep. They close when the user changes.
    func askUserToLogin(
        host: String,
        owner: String,
        wrongPerson: String?,
        canChangeUser: Bool,
        loss: UnsentPages.Loss,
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
                    loss: loss,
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
                    loss: loss,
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
        loss: UnsentPages.Loss = .nothing,
        rootViewController: UIViewController,
        router: Router
    ) -> AnyPublisher<Void, LoginAgainInteractor.LoginError> {
        let account = AppEnvironment.shared.sessionOnScreen
        return Future { promise in
            // Other requests wait for the answer, so each way must end with one.
            func askAgain() {
                guard AppEnvironment.shared.sessionOnScreen == account else { return promise(.failure(.accountLeft)) }
                ask(from: AppEnvironment.shared.topViewController ?? rootViewController)
            }
            func ask(from page: UIViewController) {
                let question = OpenQuestion(whenGone: askAgain)
                let alert = UIAlertController(
                    title: owner.isEmpty ? nil : String(localized: "Log In Again", bundle: .core),
                    message: message(owner: owner, wrongPerson: wrongPerson),
                    preferredStyle: .alert
                )
                let logIn = AlertAction(
                    String(localized: "Log In", bundle: .core),
                    style: .default,
                    handler: question.answered { promise(.success) }
                )
                alert.addAction(logIn)
                // The main way, so iOS fills it with the colour of the school, see `updateTintAppearance`.
                alert.preferredAction = logIn
                if canChangeUser {
                    let title = String(localized: "Change User", bundle: .core)
                    alert.addAction(AlertAction(title, style: .default, handler: question.answered {
                        UnsentPages.addDiscussions(to: loss) { loss in
                            // Another page can have opened since, or another account.
                            guard AppEnvironment.shared.sessionOnScreen == account else { return promise(.failure(.accountLeft)) }
                            confirmChangeOfUser(
                                losing: loss,
                                from: AppEnvironment.shared.topViewController ?? rootViewController,
                                router: router,
                                cancel: askAgain
                            ) {
                                promise(.failure(.changedUser))
                            }
                        }
                    }))
                }
                if let wrongPerson {
                    // Without the right login, the account of the owner leaves the phone.
                    let title = logoutTitle(owner: owner, wrongPerson: wrongPerson)
                    alert.addAction(AlertAction(title, style: .destructive, handler: question.answered {
                        confirmLogout(from: page, cancel: askAgain) { promise(.failure(.canceledByUser)) }
                    }))
                }
                router.show(alert, from: page)
            }
            ask(from: AppEnvironment.shared.topViewController ?? rootViewController)
        }
        .eraseToAnyPublisher()
    }

    /// Asks only if something is lost.
    /// - parameters:
    ///   - cancel: Also called if the question goes away without an answer.
    static func confirmChangeOfUser(
        losing loss: UnsentPages.Loss,
        from controller: UIViewController,
        router: Router,
        cancel: @escaping () -> Void = {},
        change: @escaping () -> Void
    ) {
        let message: String
        switch loss {
        case .nothing: return change()
        case .recording: message = String(localized: "The recording is not saved. Do you want to change user anyway?", bundle: .core)
        case .discussion: message = String(localized: "Your answer in the discussion is not sent. It can be lost if you change user.", bundle: .core)
        case .unknown: message = String(localized: "Anything that you have not sent or saved is lost.", bundle: .core)
        }
        let question = OpenQuestion(whenGone: cancel)
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel, handler: question.answered(cancel)))
        let title = loss == .unknown ? String(localized: "Change User", bundle: .core) : String(localized: "Change Anyway", bundle: .core)
        alert.addAction(AlertAction(title, style: .default, handler: question.answered(change)))
        router.show(alert, from: controller)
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

    /// The login page can have a picture behind the bar, so each button has a quiet ground of its own: glass takes on the colours of the
    /// picture, and the text does not. A bar button of the system would also cut a long name.
    private static func showOnGround(_ item: UIBarButtonItemWithCompletion, textColor: UIColor) {
        let label = UILabel()
        label.text = item.title
        label.font = .scaledNamedFont(.semibold16)
        label.textColor = textColor
        label.textAlignment = .center
        label.numberOfLines = 2
        // Both buttons fit beside each other on the smallest iPhone.
        label.preferredMaxLayoutWidth = 200
        label.maximumContentSizeCategory = .large

        let button = UIButton(primaryAction: UIAction { [weak item] _ in
            guard let item else { return }
            item.buttonDidTap(sender: item)
        })
        button.accessibilityLabel = item.title
        button.backgroundColor = .backgroundLightest
        button.layer.cornerRadius = 22
        button.addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: button.topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: button.bottomAnchor, constant: -4),
            label.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -14),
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
        let account = AppEnvironment.shared.sessionOnScreen
        return Future { promise in
            let goBack = { promise(.failure(AppEnvironment.shared.sessionOnScreen == account ? .wentBack : .accountLeft)) }
            // The page can also close without a tap, or not open at all. After an answer this does nothing: the first one counts.
            let question = OpenQuestion(whenGone: goBack)
            let controller = LoginWebViewController.create(loginDelegate: nil, method: .normalLogin)
            controller.loginCompletion = { [unowned controller] newSession in
                withExtendedLifetime(question) {
                    router.dismiss(controller) {
                        promise(.success(newSession))
                    }
                }
            }
            let logoutButton = UIBarButtonItemWithCompletion(
                // Without a login, the account leaves the phone.
                title: logoutTitle(owner: owner),
                actionHandler: { [weak controller] in
                    guard let controller else { return }
                    confirmLogout(from: controller) { [weak controller] in
                        // The question can come late, when the person has closed the login page already.
                        guard let controller else { return }
                        router.dismiss(controller) {
                            promise(.failure(.canceledByUser))
                        }
                    }
                }
            )
            // Red, because it takes an account off the phone.
            showOnGround(logoutButton, textColor: .textDanger)
            controller.navigationItem.rightBarButtonItem = logoutButton
            let cancelButton = UIBarButtonItemWithCompletion(
                title: String(localized: "Cancel", bundle: .core),
                style: .plain,
                actionHandler: { [unowned controller] in
                    router.dismiss(controller, completion: goBack)
                }
            )
            showOnGround(cancelButton, textColor: Brand.shared.linkColor)
            controller.navigationItem.leftBarButtonItem = cancelButton

            router.show(
                controller,
                // The question can have come back above another page.
                from: AppEnvironment.shared.topViewController ?? rootViewController,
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
