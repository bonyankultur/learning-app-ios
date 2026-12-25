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
    let fileNames: [String]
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

    // A wrong "it is there" loses the message, and nobody sees it. That is worse than a message that comes two times. So all that Canvas
    // gives is compared, and what cannot be compared is never "sent".

    /// The list of conversations has only the beginning of a text and no files. So each of these must still be read in full.
    /// - parameters:
    ///   - conversations: The newest ones that this person has written in.
    ///   - userID: The person who sends.
    ///   - serverClock: How far the clock of the server is before the one of the phone, in seconds.
    func candidates(in conversations: [APIConversation], userID: String, serverClock: TimeInterval) -> [APIConversation] {
        conversations.filter { conversation in
            isSameSubject(conversation)
                && isAfterStart(conversation.last_authored_message_at, serverClock: serverClock)
                && isBeginning(conversation.last_authored_message)
                && isForReceivers(conversation.audience, userID: userID) != false
        }
    }

    /// - returns: False if there can be more messages from after the start than this list has.
    func isComplete(_ conversations: [APIConversation], limit: Int, serverClock: TimeInterval) -> Bool {
        guard conversations.count >= limit, let oldest = conversations.last else { return true }
        return !isAfterStart(oldest.last_authored_message_at, serverClock: serverClock)
    }

    /// - parameters:
    ///   - conversation: In full, the one that this message answers.
    func outcome(inAnswered conversation: APIConversation, userID: String, serverClock: TimeInterval) -> Outcome {
        let found = (conversation.messages ?? []).filter { isSame($0, userID: userID, serverClock: serverClock) }
        if found.isEmpty { return .notSent }
        return found.contains { isForReceivers($0.participating_user_ids, userID: userID) == true } ? .sent : .unclear
    }

    /// - parameters:
    ///   - candidates: In full.
    ///   - isComplete: False if there can be more of them.
    func outcome(inNew candidates: [APIConversation], isComplete: Bool, userID: String, serverClock: TimeInterval) -> Outcome {
        let found = candidates.filter { conversation in
            isSameSubject(conversation)
                && isForReceivers(conversation.audience, userID: userID) != false
                && (conversation.messages ?? []).contains { message in
                    isSame(message, userID: userID, serverClock: serverClock)
                        && Set((message.forwarded_messages ?? []).map(\.id.value)) == Set(parameters.includedMessages ?? [])
                }
        }
        if found.isEmpty { return isComplete ? .notSent : .unclear }
        guard found.allSatisfy({ isForReceivers($0.audience, userID: userID) == true }) else { return .unclear }
        guard parameters.bulkMessage else { return .sent }

        let reached = Set(found.flatMap { $0.audience ?? [] }.map(\.value))
        let missing = parameters.recipientIDs.filter { !reached.contains($0) }
        if missing.isEmpty { return .sent }
        return isComplete ? .missing(recipientIDs: missing) : .unclear
    }

    // MARK: - Compare

    private func isSame(_ message: APIConversationMessage, userID: String, serverClock: TimeInterval) -> Bool {
        let names = (message.attachments ?? []).map { $0.display_name.nilIfEmpty ?? $0.filename }
        return message.author_id.value == userID
            && isAfterStart(message.created_at, serverClock: serverClock)
            && Self.plain(message.body) == Self.plain(parameters.body)
            && names.sorted() == fileNames.sorted()
    }

    private func isSameSubject(_ conversation: APIConversation) -> Bool {
        Self.plain(conversation.subject ?? "") == Self.plain(parameters.subject)
    }

    /// - returns: Nil if it is not known, because a receiver is a whole group, for example all teachers of a course.
    private func isForReceivers(_ people: [ID]?, userID: String) -> Bool? {
        guard let people, parameters.recipientIDs.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return nil }
        // Canvas does not always name the person who sends.
        let reached = Set(people.map(\.value)).subtracting([userID])
        let receivers = Set(parameters.recipientIDs).subtracting([userID])
        return parameters.bulkMessage ? reached.count == 1 && reached.isSubset(of: receivers) : reached == receivers
    }

    private func isAfterStart(_ date: Date?, serverClock: TimeInterval) -> Bool {
        guard let date else { return false }
        // The server writes whole seconds, and its answer needs some time to come here.
        return date >= startedAt.addingTimeInterval(serverClock - 5)
    }

    /// In the list Canvas gives only the first 100 signs of a text, the last ones as dots.
    private func isBeginning(_ shown: String?) -> Bool {
        guard let shown else { return false }
        let signs = Array(parameters.body.unicodeScalars)
        return signs.count <= 100
            ? Self.plain(shown) == Self.plain(parameters.body)
            : Array(shown.unicodeScalars).prefix(90) == signs.prefix(90)
    }

    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
