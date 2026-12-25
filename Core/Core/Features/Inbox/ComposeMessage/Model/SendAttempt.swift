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

/// One press of the button to send that ended without a clear answer. The server can have the message all the same.
struct SendAttempt {
    let parameters: MessageParameters
    let isAnswer: Bool
    /// By the clock of the phone.
    let startedAt: Date

    /// What the server says about an attempt.
    enum Outcome: Equatable {
        case notSent
        case sent
        /// Each receiver gets a conversation of their own, and these have none yet.
        case missing(recipientIDs: [String])
        /// Something is there, but it does not say clearly who has got it.
        case unclear
    }

    /// Whether the person sends the same again. The receivers have no order.
    func isSame(as other: MessageParameters, isAnswer: Bool) -> Bool {
        self.isAnswer == isAnswer
            && parameters.subject == other.subject
            && parameters.body == other.body
            && Set(parameters.recipientIDs) == Set(other.recipientIDs)
            && Set(parameters.attachmentIDs) == Set(other.attachmentIDs)
            && parameters.context == other.context
            && parameters.conversationID == other.conversationID
            && parameters.includedMessages == other.includedMessages
            && parameters.bulkMessage == other.bulkMessage
    }

    /// Whether the server can have the message although the app got this error. It cannot if the message never left the phone, or if the
    /// server itself said no.
    static func canHaveArrived(after error: Error) -> Bool {
        if case .unauthorized? = error as? APIError { return false }
        let error = error as NSError

        if error.domain == NSURLErrorDomain {
            let neverLeft = [
                NSURLErrorNotConnectedToInternet, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed,
                NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff, NSURLErrorCallIsActive, NSURLErrorSecureConnectionFailed
            ]
            return !neverLeft.contains(error.code)
        }
        return ![HttpError.badRequest, HttpError.unauthorized, HttpError.forbidden, HttpError.notFound].contains(error.code)
    }

    // MARK: - Search

    /// - parameters:
    ///   - messages: All messages of the conversation that this one answers.
    ///   - serverClock: How far the clock of the server is before the one of the phone, in seconds.
    func outcome(in messages: [APIConversationMessage], userID: String, serverClock: TimeInterval) -> Outcome {
        let isThere = messages.contains { message in
            message.author_id.value == userID
                && isAfterStart(message.created_at, serverClock: serverClock)
                && Self.plain(message.body) == Self.plain(parameters.body)
                && (message.attachments?.count ?? 0) == parameters.attachmentIDs.count
        }
        return isThere ? .sent : .notSent
    }

    /// - parameters:
    ///   - conversations: The newest ones that this person has written in.
    ///   - isComplete: False if there are older ones that the list does not have.
    func outcome(in conversations: [APIConversation], isComplete: Bool, serverClock: TimeInterval) -> Outcome {
        let found = conversations.filter { conversation in
            Self.plain(conversation.subject ?? "") == Self.plain(parameters.subject)
                && isAfterStart(conversation.last_authored_message_at, serverClock: serverClock)
                && isBeginning(conversation.last_authored_message)
        }
        guard !found.isEmpty else { return .notSent }
        guard parameters.bulkMessage else { return .sent }

        // A receiver can also be a whole group, and then the names of the people do not tell who is missing.
        let reached = Set(found.flatMap { $0.audience ?? [] }.map(\.value))
        let missing = parameters.recipientIDs.filter { !reached.contains($0) }
        if missing.isEmpty { return .sent }
        let isEachAPerson = parameters.recipientIDs.allSatisfy { $0.allSatisfy(\.isNumber) }
        let isOldestFromBefore = conversations.last.map { !isAfterStart($0.last_authored_message_at, serverClock: serverClock) } ?? true
        guard isEachAPerson, reached.isSubset(of: parameters.recipientIDs), isComplete || isOldestFromBefore else { return .unclear }
        return .missing(recipientIDs: missing)
    }

    private func isAfterStart(_ date: Date?, serverClock: TimeInterval) -> Bool {
        guard let date else { return false }
        // The server writes whole seconds, and its answer needs some time to come here.
        return date >= startedAt.addingTimeInterval(serverClock - 5)
    }

    /// In the list Canvas gives only the first 100 signs of a text, the last ones as dots.
    private func isBeginning(_ shown: String?) -> Bool {
        guard let shown else { return false }
        let shownSigns = Array(shown.unicodeScalars)
        let signs = Array(parameters.body.unicodeScalars)
        return signs.count <= 100 ? Self.plain(shown) == Self.plain(parameters.body) : shownSigns.prefix(90) == signs.prefix(90)
    }

    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
