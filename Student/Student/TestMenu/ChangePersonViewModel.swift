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

#if TEST_MENU

import Core
import UIKit

/// "Byt person": the logins that are saved on this phone, as "Sparade konton" on the start page. There is no password in it, so a
/// person who has never logged in on this phone is not here. A child's view is not a login: it stays under "Byt användare".
final class ChangePersonViewModel {

    struct Person: Equatable, Identifiable {
        let session: LoginSession
        let isOpen: Bool

        var id: String { session.uniqueID }
    }

    let persons: [Person]
    private let env: AppEnvironment

    init(env: AppEnvironment, sessions: Set<LoginSession> = LoginSession.sessions) {
        self.env = env
        persons = LoginSession.savedAccounts(in: sessions).map { Person(session: $0, isOpen: $0 == env.currentSession) }
    }

    /// The same way as "Logga in med ett annat konto" and then a tap on the start page. So all that belongs to the former person
    /// closes and goes, also a parent's reminders.
    func open(_ person: Person) {
        guard !person.isOpen else { return closeMenu() }
        guard isOnline else { return }
        askToChange { [env] in
            if let shown = env.currentSession, shown.isChildView, shown.original() == person.session {
                // The parent comes back from the child's view and has not left the phone.
                UnsentPages.willCloseForAnotherUser(env: env)
                env.window?.rootViewController?.dismiss(animated: false)
                env.loginDelegate?.stopActing(as: shown)
                return
            }
            env.loginDelegate?.changeUser()
            env.window?.rootViewController = LoadingViewController.create()
            env.loginDelegate?.userDidLogin(session: person.session.bumpLastUsedAt())
        }
    }

    func logInWithAnotherAccount() {
        guard isOnline else { return }
        askToChange { [env] in
            env.loginDelegate?.changeUser()
            // The start page turns onto the screen first. It also asks again if there is a network, and that takes a moment.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard env.window?.isShowingLoginStartViewController == true else { return }
                (env.window?.rootViewController as? LoginNavigationController)?.logIn()
            }
        }
    }

    /// The same question as "Byt användare" in the side menu. The pages below the menu stay open until the answer, because they can hold
    /// something that is not sent.
    private func askToChange(_ change: @escaping () -> Void) {
        closeMenu { [env] in UnsentPages.askBeforeChangeOfUser(env: env, change: change) }
    }

    /// Without a network no account opens, and the only way back from there is a logout.
    private var isOnline: Bool {
        guard OfflineModeAssembly.make().isNetworkOffline() else { return true }
        UIAlertController.showItemNotAvailableInOfflineAlert()
        return false
    }

    private func closeMenu(completion: @escaping () -> Void = {}) {
        let menu = env.window?.rootViewController?.withPresentedPages.first { $0 is TestMenuController }
        guard let pageBelow = menu?.presentingViewController else { return completion() }
        pageBelow.dismiss(animated: false, completion: completion)
    }
}

#endif
