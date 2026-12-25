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

/// One of several conversations that get the same message. The draft keeps them, so that nobody gets it two times.
struct MessageDelivery: Codable, Equatable {

    enum State: String, Codable {
        /// Not sent, or the server has said no.
        case waiting
        /// Sent, but the server has not answered.
        case open
        case sent
    }

    let target: MessageTarget
    private(set) var state = State.waiting
    private(set) var attempt: SendAttempt?
    private(set) var lastSentAt: Date?

    init(target: MessageTarget) {
        self.target = target
    }

    /// Also after "Send Anyway" without a network: an earlier send can have arrived all the same.
    var canBeOnServer: Bool { attempt != nil }

    /// The server can still save it, and no question to it can see that.
    var canStillArrive: Bool {
        guard canBeOnServer, state != .sent, let lastSentAt else { return false }
        return (0..<MessageDraft.waitingTime).contains(Clock.now.timeIntervalSince(lastSentAt))
    }

    mutating func startSend(_ parameters: MessageParameters) {
        if attempt == nil {
            attempt = SendAttempt(parameters: parameters, isAnswer: false, startedAt: Clock.now)
        } else {
            attempt?.countOneMore()
        }
        lastSentAt = Clock.now
        state = .open
    }

    mutating func didArrive() {
        state = .sent
    }

    /// - parameters:
    ///   - canGoOutAgain: The server does not have it, or the person has confirmed a second send.
    mutating func didNotFind(canGoOutAgain: Bool) {
        state = canGoOutAgain ? .waiting : .open
    }

    /// This send is out of the question. An earlier one without an answer can still be there.
    mutating func wasRefused(before earlier: MessageDelivery) {
        self = earlier
    }
}
