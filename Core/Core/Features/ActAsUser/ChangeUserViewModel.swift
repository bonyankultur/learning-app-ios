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
import Foundation

final class ChangeUserViewModel: ObservableObject {

    struct Person: Equatable, Identifiable {
        let session: LoginSession
        let isShown: Bool

        var id: String { session.uniqueID }
    }

    /// The person who has logged in is always the first one.
    @Published private(set) var persons: [Person] = []

    private let env: AppEnvironment
    private let shown: LoginSession?
    private var subscription: AnyCancellable?

    init(env: AppEnvironment, sessions: Set<LoginSession> = LoginSession.sessions) {
        self.env = env
        self.shown = env.sessionOnScreen
        guard let shown else { return }

        let parent = shown.isChildView ? shown.original(in: sessions) : shown
        update(parent: parent, children: shown.isChildView ? [shown] : [])

        guard let parent else { return }
        // The nightly download can have the login of another account in `env`.
        let api = shown.isChildView || env.isBusyForAnotherAccount ? API(parent) : env.api
        subscription = OwnChildrenInteractor(api: api)
            .children()
            .sink { [weak self, api] children in
                _ = api
                // The child on the screen stays in the list, also when the question failed.
                guard !children.isEmpty else { return }
                self?.update(parent: parent, children: children)
            }
    }

    func select(_ person: Person, from controller: WeakViewController) {
        env.router.dismiss(controller) { [env, shown] in
            guard !person.isShown, let shown, let delegate = env.loginDelegate else { return }
            Self.warnIfSomethingIsLost(env: env) {
                if !person.session.isChildView {
                    delegate.stopActing(as: shown)
                    return
                }
                if shown.isChildView {
                    delegate.userDidStopActing(as: shown)
                }
                delegate.startActing(as: person.session)
            }
        }
    }

    func logInWithAnotherAccount(from controller: WeakViewController) {
        env.router.dismiss(controller) { [env] in
            Self.warnIfSomethingIsLost(env: env) { env.loginDelegate?.changeUser() }
        }
    }

    /// The page with the choice has closed, and the person can open it again before a discussion has answered. The first choice counts.
    private static var isAskingPages = false

    private static func warnIfSomethingIsLost(env: AppEnvironment, change: @escaping () -> Void) {
        guard !isAskingPages else { return }
        isAskingPages = true
        let account = env.sessionOnScreen
        // The account can also change without this choice, for example with a notice.
        let changeIfStillThere = { if env.sessionOnScreen == account { change() } }
        UnsentPages.addDiscussions(to: UnsentPages.loss(env: env), env: env) { loss in
            isAskingPages = false
            guard env.sessionOnScreen == account, let page = env.topViewController else { return changeIfStillThere() }
            LoginAgainViewModel.confirmChangeOfUser(losing: loss, from: page, router: env.router, change: changeIfStillThere)
        }
    }

    private func update(parent: LoginSession?, children: [LoginSession]) {
        persons = ([parent].compactMap { $0 } + children).map { Person(session: $0, isShown: $0 == shown) }
    }
}
