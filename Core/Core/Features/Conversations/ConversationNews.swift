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

    /// The clock of the phone can be set, and this one cannot.
    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    /// No question to the server is on its way for so long.
    private static let longestWait: TimeInterval = 600

    private let lock = NSLock()
    private var arrived: [String: [(messageID: String, at: TimeInterval)]] = [:]
    private var newestQuestion: [String: TimeInterval] = [:]

    func didArrive(_ messageIDs: [String], in conversationID: String) {
        let now = Self.now
        lock.withLock {
            let recent = arrived[conversationID, default: []].filter { now - $0.at < Self.longestWait }
            arrived[conversationID] = recent + messageIDs.map { ($0, now) }
        }
    }

    /// - parameters:
    ///   - askedAt: When the question went out, see `now`.
    /// - returns: The messages that must stay, also if the answer does not have them. Nil if a later question has its answer already. Then this
    ///   one is too old for the page.
    func messagesToKeep(in conversationID: String, askedAt: TimeInterval) -> Set<String>? {
        lock.withLock {
            guard askedAt >= newestQuestion[conversationID] ?? 0 else { return nil }
            newestQuestion[conversationID] = askedAt
            return Set(arrived[conversationID, default: []].filter { $0.at >= askedAt }.map(\.messageID))
        }
    }
}
