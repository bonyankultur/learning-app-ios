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

/// What the phone has learned of a conversation while a question to the server was on its way.
///
/// The answer to that question has all messages, but only those from the time of the question. Without this it would take an own answer off the
/// page that arrived in the meantime, and the person would write it again.
final class ConversationNews {
    static let shared = ConversationNews()

    /// Two people of a family can be in the same conversation on one phone, and each of them has messages of their own there.
    struct Question: Codable, Equatable {
        let personID: String
        let askedAt: TimeInterval

        /// - parameters:
        ///   - session: Who asks. Another person can have the app open when the answer comes.
        init(of session: LoginSession?) {
            personID = session?.uniqueID ?? ""
            askedAt = ConversationNews.now
        }
    }

    private struct Key: Hashable {
        let personID: String
        let conversationID: String
    }

    /// The clock of the phone can be set, and this one cannot.
    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    /// No question to the server is on its way for so long.
    private static let longestWait: TimeInterval = 600

    private let lock = NSLock()
    private var arrived: [Key: [(messageID: String, at: TimeInterval)]] = [:]
    private var newestQuestion: [Key: TimeInterval] = [:]
    private var ownTexts: [Key: (own: OwnText, at: TimeInterval)] = [:]
    /// The person has made them unread by hand. They stay so until the person opens them again.
    private var markedUnread: Set<Key> = []
    private var states: [Key: (state: ConversationWorkflowState, since: TimeInterval, isOnItsWay: Bool)] = [:]

    func didArrive(_ messageIDs: [String], in conversationID: String, for question: Question) {
        let key = Key(personID: question.personID, conversationID: conversationID)
        let now = Self.now
        lock.withLock {
            let recent = arrived[key, default: []].filter { now - $0.at < Self.longestWait }
            arrived[key] = recent + messageIDs.map { ($0, now) }
        }
    }

    /// - returns: The messages that must stay, also if the answer does not have them. Nil if a later question has its answer already. Then this
    ///   one is too old for the page.
    func messagesToKeep(in conversationID: String, after question: Question) -> Set<String>? {
        let key = Key(personID: question.personID, conversationID: conversationID)
        return lock.withLock {
            guard question.askedAt >= newestQuestion[key] ?? 0 else { return nil }
            newestQuestion[key] = question.askedAt
            return Set(arrived[key, default: []].filter { $0.at >= question.askedAt }.map(\.messageID))
        }
    }

    // MARK: - Own text in the list

    struct OwnText: Equatable {
        let text: String
        /// When it was written, by the clock of the server if that one is known.
        let date: Date
    }

    func didWrite(_ own: OwnText, in conversationID: String, of personID: String) {
        let key = Key(personID: personID, conversationID: conversationID)
        lock.withLock { ownTexts[key] = (own, Self.now) }
    }

    /// - parameters:
    ///   - lastAuthoredAt: The newest message of this person that the answer knows. Somebody can have written after it, and that is the newer text.
    /// - returns: The text that must stay in the list, because the answer to this question does not know it yet.
    func ownTextToKeep(in conversationID: String, after question: Question, lastAuthoredAt: Date?) -> OwnText? {
        let key = Key(personID: question.personID, conversationID: conversationID)
        guard let known = lock.withLock({ ownTexts[key] }), known.at >= question.askedAt else { return nil }
        return known.own.date > lastAuthoredAt ?? .distantPast ? known.own : nil
    }

    // MARK: - Read, unread and archived

    /// The server says that the conversation is read, perhaps on another device.
    ///
    /// That was so at the time of the question. Somebody can have written before the answer came, and a question from after that knows more. A later
    /// change on this phone knows more too, so the time never goes back.
    func didRead(_ conversationID: String, isArchived: Bool, for question: Question) {
        let key = Key(personID: question.personID, conversationID: conversationID)
        lock.withLock {
            if let known = states[key], known.since > question.askedAt { return }
            states[key] = (isArchived ? .archived : .read, question.askedAt, false)
            markedUnread.remove(key)
        }
    }

    /// The person has changed it on this phone, and the server gets it now.
    /// - returns: Call it with the answer: true if the server has taken it.
    func stateWillChange(to state: ConversationWorkflowState, in conversationID: String, of session: LoginSession?) -> (Bool) -> Void {
        let key = Key(personID: session?.uniqueID ?? "", conversationID: conversationID)
        let since = Self.now
        lock.withLock {
            states[key] = (state, since, true)
            if state == .unread { markedUnread.insert(key) } else { markedUnread.remove(key) }
        }
        return { [self] isTaken in
            lock.withLock {
                // The person can have changed it once more.
                guard states[key]?.since == since else { return }
                states[key] = isTaken ? (state, Self.now, false) : nil
                if !isTaken { markedUnread.remove(key) }
            }
        }
    }

    func didOpen(_ conversationID: String, of session: LoginSession?) {
        let key = Key(personID: session?.uniqueID ?? "", conversationID: conversationID)
        lock.withLock { _ = markedUnread.remove(key) }
    }

    /// For a conversation on the screen that is unread in the answer to this question.
    /// - returns: False if the server hears it already, or if the person wants it to stay unread. A load in the background must not take that away.
    func mustTellThatItIsRead(_ conversationID: String, after question: Question) -> Bool {
        let key = Key(personID: question.personID, conversationID: conversationID)
        return stateToKeep(in: conversationID, after: question) == nil && !lock.withLock { markedUnread.contains(key) }
    }

    /// - returns: The state that must stay, because the answer to this question does not know it yet. Nil if the answer is right.
    func stateToKeep(in conversationID: String, after question: Question) -> ConversationWorkflowState? {
        let key = Key(personID: question.personID, conversationID: conversationID)
        return lock.withLock {
            guard let known = states[key] else { return nil }
            let isOnItsWay = known.isOnItsWay && Self.now - known.since < Self.longestWait
            return isOnItsWay || known.since >= question.askedAt ? known.state : nil
        }
    }

    /// At the logout.
    func forget(_ session: LoginSession) {
        lock.withLock {
            arrived = arrived.filter { $0.key.personID != session.uniqueID }
            newestQuestion = newestQuestion.filter { $0.key.personID != session.uniqueID }
            states = states.filter { $0.key.personID != session.uniqueID }
            markedUnread = markedUnread.filter { $0.personID != session.uniqueID }
            ownTexts = ownTexts.filter { $0.key.personID != session.uniqueID }
        }
    }
}
