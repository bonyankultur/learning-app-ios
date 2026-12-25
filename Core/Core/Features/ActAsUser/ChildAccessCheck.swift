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

/// The right of a parent to open the app as the child can end at any time. The server then answers each call with 401.
/// But 401 has other reasons too, so the app asks again before it goes back to the parent.
public final class ChildAccessCheck {
    public static let shared = ChildAccessCheck()

    private let env: AppEnvironment
    private var isChecking = false
    private var mustLeave = false
    private var subscription: AnyCancellable?

    init(env: AppEnvironment = .shared) {
        self.env = env
    }

    /// - parameters:
    ///   - mustLeave: The child's view could not start, so there is no page to stay on.
    public func verify(_ session: LoginSession, mustLeave: Bool = false) {
        performUIUpdate { [self] in
            guard session.isChildView, env.currentSession == session else { return }
            self.mustLeave = self.mustLeave || mustLeave
            guard !isChecking else { return }
            isChecking = true

            subscription = Self.hasEnded(for: session)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] hasEnded in self?.finish(session, hasEnded: hasEnded) }
        }
    }

    private func finish(_ session: LoginSession, hasEnded: Bool) {
        let mustLeave = mustLeave
        isChecking = false
        self.mustLeave = false
        guard env.currentSession == session, hasEnded || mustLeave else { return }

        guard mustLeave || !Self.hasPageOnTop(env: env) else { return }
        env.loginDelegate?.childViewDidEnd(session, isRefused: hasEnded)
    }

    /// A page on top can hold a text or a recording that is not handed in. So the child's view does not close under it, and the next
    /// refused call after it closes asks again.
    static func hasPageOnTop(env: AppEnvironment) -> Bool {
        env.window?.rootViewController?.presentedViewController != nil
    }

    /// Yes, only if the server refuses the child and still knows the parent with the same key.
    private static func hasEnded(for session: LoginSession) -> AnyPublisher<Bool, Never> {
        let parent = LoginSession(
            accessToken: session.accessToken,
            baseURL: session.baseURL,
            userID: session.originalUserID ?? "",
            userName: ""
        )
        return Publishers.Zip(status(of: session), status(of: parent))
            .map { child, parent in child == 401 && parent == 200 }
            .eraseToAnyPublisher()
    }

    private static func status(of session: LoginSession) -> AnyPublisher<Int?, Never> {
        let api = API(session)
        return Future { promise in
            api.makeRequest(GetUserRequest(userID: "self"), refreshToken: false) { _, response, _ in
                promise(.success((response as? HTTPURLResponse)?.statusCode))
            }
        }
        .handleEvents(receiveCompletion: { _ in _ = api })
        .eraseToAnyPublisher()
    }
}
