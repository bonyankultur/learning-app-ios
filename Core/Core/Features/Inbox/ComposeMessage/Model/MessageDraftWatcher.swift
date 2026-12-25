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
import UIKit

/// Finds out whether a message has arrived that the app sent without an answer. It only asks, and it never sends.
public final class MessageDraftWatcher {
    public static let shared = MessageDraftWatcher()

    /// After a send, in seconds. At the last one the message is no longer expected.
    private static let moments = [60, 300, MessageDraft.waitingTime]

    private let store: MessageDraftStore
    private let ask: (AppEnvironment, LoginSession, [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error>
    private var env: AppEnvironment?
    private var timer: Timer?
    private var asked: [String: AnyCancellable] = [:]
    private var subscriptions = Set<AnyCancellable>()

    init(
        store: MessageDraftStore = MessageDraftStore(),
        ask: @escaping (AppEnvironment, LoginSession, [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error> = { env, owner, attempts in
            SendAttemptInteractor(env: env, owner: owner).outcomes(of: attempts)
        }
    ) {
        self.store = store
        self.ask = ask
    }

    deinit {
        timer?.invalidate()
    }

    /// When a person has opened the app or an account.
    public func start(env: AppEnvironment) {
        self.env = env
        if subscriptions.isEmpty {
            NotificationCenter.default
                .publisher(for: UIApplication.didBecomeActiveNotification)
                .sink { [weak self] _ in self?.look() }
                .store(in: &subscriptions)
            NotificationCenter.default
                .publisher(for: MessageDraftStore.didChange)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.planNextLook() }
                .store(in: &subscriptions)
        }
        look()
    }

    func look() {
        planNextLook()
        guard let env, let session = env.currentSession, session == env.sessionOnScreen else { return }

        for draft in store.drafts(of: session) where draft.isAsSent && asked[draft.id] == nil {
            asked[draft.id] = ask(env, session, draft.attempts)
                .receive(on: DispatchQueue.main)
                .sink(
                    receiveCompletion: { [weak self] _ in self?.asked[draft.id] = nil },
                    receiveValue: { [weak self] outcomes in
                        if outcomes.contains(.sent) { self?.didFind(draft, of: session) }
                    }
                )
        }
    }

    private func didFind(_ draft: MessageDraft, of session: LoginSession) {
        // In the meantime the person can have opened it, sent it again or logged out.
        guard let env, env.currentSession == session,
              store.drafts(of: session).contains(where: { $0.id == draft.id && $0.lastSentAt == draft.lastSentAt })
        else { return }
        store.remove(draft.id, of: session)
        env.topViewController?.snackBarOnScreen().showSnack(String(localized: "Message sent", bundle: .core))
    }

    private func planNextLook() {
        timer?.invalidate()
        guard let env, let session = env.currentSession else { return }
        let now = Clock.now
        let next = store.drafts(of: session)
            .filter { $0.state == .waiting }
            .compactMap(\.lastSentAt)
            .flatMap { sentAt in Self.moments.map { sentAt.addingTimeInterval($0) } }
            .filter { $0 > now }
            .min()
        guard let next else { return }

        let timer = Timer(fire: next.addingTimeInterval(0.1), interval: 0, repeats: false) { [weak self] _ in
            // The row can have another state now, also if the server does not answer.
            NotificationCenter.default.post(name: MessageDraftStore.didChange, object: nil)
            self?.look()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
