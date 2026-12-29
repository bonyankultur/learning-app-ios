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

    /// At the logout.
    func forget(_ session: LoginSession) {
        lock.withLock {
            arrived = arrived.filter { $0.key.personID != session.uniqueID }
            newestQuestion = newestQuestion.filter { $0.key.personID != session.uniqueID }
        }
    }
}
