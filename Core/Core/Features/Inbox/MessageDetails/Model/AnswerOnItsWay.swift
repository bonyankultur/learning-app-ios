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

import Foundation

/// An answer of the person that nobody has confirmed yet. Its conversation shows it, or the person would write it once more.
struct AnswerOnItsWay: Identifiable, Equatable {
    /// The one of the draft.
    let id: String
    let state: InboxMessageListItemViewModel.DraftState
    let text: String
    let recipients: [Recipient]
    let sentAt: Date?
    private let otherMessageIDs: Set<String>
    /// When equal answers went out that have no row here any more. Each of them has a message of its own.
    private let takenStarts: [Date]

    /// The page of the draft has the way to go on. While the message can still arrive, there is nothing to do.
    var canOpen: Bool { state != .waiting }

    /// What stands under it, where the other messages have "Reply".
    var linkText: String? {
        guard canOpen else { return nil }
        // Perhaps it has arrived, and a new try would send it a second time. So the page comes first.
        return state == .maybeSent ? String(localized: "Open", bundle: .core) : String(localized: "Retry", bundle: .core)
    }

    /// - returns: Nil for a draft that the person has not sent, and for anything but an answer in this conversation.
    init?(draft: MessageDraft, conversationID: String) {
        // A forwarded message knows its old conversation too, but it goes to another one.
        guard draft.conversationID == conversationID, [.reply, .replyAll].contains(draft.kind), draft.hasOnlyLeftOutFiles != true,
              let state = InboxMessageListItemViewModel(draft: draft).draftState, [.waiting, .maybeSent, .notSent].contains(state)
        else { return nil }
        id = draft.id
        self.state = state
        recipients = draft.content.recipients
        let attempt = draft.isAsSent ? draft.attempts.last : nil
        // The text as it went out also says that there was only a file.
        text = attempt?.parameters.body ?? draft.ownText.nilIfEmpty ?? String(localized: "[Attached file]", bundle: .core)
        sentAt = attempt?.startedAt
        otherMessageIDs = attempt?.otherMessageIDs ?? []
        takenStarts = attempt?.takenEqualOnes?.flatMap { Array(repeating: $0.key, count: $0.value) } ?? []
    }

    /// The conversation can have the message before the app has asked for it. Then both would stand there.
    ///
    /// Each message stands for one answer only: with "Yes" and "Yes" again, one that has arrived must not hide the other one.
    /// - returns: The IDs of the answers that the conversation has.
    static func arrived(_ answers: [AnswerOnItsWay], in messages: [ConversationMessage], myID: String) -> Set<String> {
        var messages = messages
            .filter { $0.authorID == myID }
            .sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
        let answers = answers.sorted { ($0.sentAt ?? .distantPast) < ($1.sentAt ?? .distantPast) }
        return answers.reduce(into: []) { arrived, answer in
            // The earlier answers take the first ones, also those from before this answer.
            let start = (answer.takenStarts + [answer.sentAt].compactMap { $0 }).min()
            let equal = messages.indices.filter { answer.canBe(messages[$0], from: start) }.dropFirst(answer.takenStarts.count)
            guard let index = equal.first(where: { answer.canBe(messages[$0], from: answer.sentAt) }) else { return }
            messages.remove(at: index)
            arrived.insert(answer.id)
        }
    }

    private func canBe(_ message: ConversationMessage, from start: Date?) -> Bool {
        guard let start, let createdAt = message.createdAt, !otherMessageIDs.contains(message.id) else { return false }
        // The clock of the phone can be some seconds before the one of the server.
        return message.body.trimmed() == text.trimmed() && createdAt > start.addingTimeInterval(-60)
    }
}
