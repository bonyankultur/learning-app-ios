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

/// The rows at the top of a conversation for the answers that are on their way, or that did not go out.
final class AnswersOnTheirWay {
    let rows = CurrentValueSubject<[AnswerOnItsWay], Never>([])

    private let store: MessageDraftStore
    private let session: LoginSession
    private let refresh: () -> AnyPublisher<Void, Never>
    private var conversationID: String?
    private var messages: [ConversationMessage] = []
    private var refreshing: AnyCancellable?
    /// The answer of the send has the message, and it can reach the page a moment after the draft has gone. Then no load is needed.
    private static let timeToArrive: TimeInterval = 0.3
    private var subscriptions = Set<AnyCancellable>()

    /// - parameters:
    ///   - refresh: Loads the conversation again.
    init(
        store: MessageDraftStore,
        session: LoginSession,
        conversationID: AnyPublisher<String?, Never>,
        messages: AnyPublisher<[ConversationMessage], Never>,
        refresh: @escaping () -> AnyPublisher<Void, Never>
    ) {
        self.store = store
        self.session = session
        self.refresh = refresh

        conversationID
            .sink { [weak self] id in
                self?.conversationID = id
                self?.update()
            }
            .store(in: &subscriptions)
        messages
            .sink { [weak self] messages in
                self?.messages = messages
                self?.update()
            }
            .store(in: &subscriptions)
        NotificationCenter.default
            .publisher(for: MessageDraftStore.didChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.update() }
            .store(in: &subscriptions)
    }

    private var current: [AnswerOnItsWay] {
        guard let conversationID else { return [] }
        let answers = store.drafts(of: session).compactMap { AnswerOnItsWay(draft: $0, conversationID: conversationID) }
        let arrivedIDs = AnswerOnItsWay.arrived(answers, in: messages, myID: session.userID)
        return answers.filter { !arrivedIDs.contains($0.id) }
    }

    private func update() {
        let new = current
        let missing = missingIDs(in: new)
        if refreshing != nil {
            guard missing.isEmpty else { return }
            refreshing = nil
        }
        guard new != rows.value else { return }

        if missing.isEmpty { rows.send(new) } else { load(for: missing) }
    }

    /// The draft has gone, for example because the server has the message. The row waits for the real one, or the answer would be nowhere for
    /// a moment.
    private func missingIDs(in new: [AnswerOnItsWay]) -> Set<String> {
        let arrivedIDs = AnswerOnItsWay.arrived(rows.value, in: messages, myID: session.userID)
        return Set(rows.value.map(\.id)).subtracting(new.map(\.id)).subtracting(arrivedIDs)
    }

    private func load(for missing: Set<String>) {
        refreshing = Just(())
            .delay(for: .seconds(Self.timeToArrive), scheduler: DispatchQueue.main)
            .flatMap { [refresh] in refresh() }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                refreshing = nil
                let new = current
                // One more answer can have arrived while this was on its way, and it is not in it. The person would write it again.
                let later = missingIDs(in: new).subtracting(missing)
                rows.send(rows.value.filter { later.contains($0.id) } + new)
                if !later.isEmpty { load(for: later) }
            }
    }
}
