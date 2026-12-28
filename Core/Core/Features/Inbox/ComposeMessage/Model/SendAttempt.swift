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
struct SendAttempt: Codable, Equatable {
    let parameters: MessageParameters
    let isAnswer: Bool
    /// By the clock of the phone.
    let startedAt: Date
    /// How many times the person has sent it. Each of them can arrive. Nil means once.
    private(set) var sendCount: Int?
    /// The family that it went to, if it went to one. Its names are for the person who looks at it later.
    var target: MessageTarget?
    /// Own messages in the conversation that are another one for sure. A short answer like "Yes" can stand there more than once. Nil in a draft
    /// of an earlier version.
    var otherMessageIDs: Set<String>?
    /// Equal answers that Canvas has taken without saying which message they are: when they went out, and how many times. Their messages have no
    /// draft here any more, and they must not be taken for this one.
    var takenEqualOnes: [Date: Int]?
    /// From 100 people on, Canvas puts a message into the conversation a moment later. Its reply has this ID in place of the real one.
    static let placeholderID = "0"
    /// Only in a question, and never saved: how many equal answers of the other drafts went out before and after this one.
    private(set) var twinsBefore: Int?
    private(set) var twinsAfter: Int?

    /// What the server says about an attempt.
    enum Outcome: Equatable {
        case notSent
        case sent
        /// Each receiver gets a conversation of their own, and these have none yet.
        case missing(recipientIDs: [String])
        /// Something is there, but it does not say clearly who has got it.
        case unclear
    }

    /// How many conversations it makes. A receiver can also be a whole group, and then nobody knows.
    var conversationCount: Int {
        !isAnswer && parameters.bulkMessage ? Set(parameters.recipientIDs).count : 1
    }

    mutating func countOneMore() {
        sendCount = (sendCount ?? 1) + 1
    }

    /// - parameters:
    ///   - others: The attempts of all other drafts, of any age: a much later message fits an old attempt too. One too many only makes the app
    ///     less sure.
    mutating func countTwins(among others: [SendAttempt]) {
        let twins = others.filter { isAnswer && isSame(as: $0.parameters, isAnswer: $0.isAnswer) }
        // One of them can still have its draft for a moment. By its start, it counts once.
        let counts = twins.reduce(into: takenEqualOnes ?? [:]) { $0[$1.startedAt] = $1.sendCount ?? 1 }
        twinsBefore = counts.filter { $0.key <= startedAt }.values.reduce(0, +)
        twinsAfter = counts.filter { $0.key > startedAt }.values.reduce(0, +)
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
            // An answer leaves some of the older messages out, and an earlier version of the app did not.
            && (isAnswer || parameters.includedMessages == other.includedMessages)
            && parameters.bulkMessage == other.bulkMessage
    }

    /// Whether the server can have the message although the app got this error. It cannot if the message never left the phone, or if the
    /// server itself said no.
    /// - parameters:
    ///   - seconds: How long the request took.
    static func canHaveArrived(after error: Error, seconds: TimeInterval) -> Bool {
        if case .unauthorized? = error as? APIError { return false }
        if neverLeft(error, seconds: seconds) { return false }
        let refusals = [
            HttpError.badRequest, HttpError.unauthorized, HttpError.forbidden, HttpError.notFound, HttpError.tooLarge, HttpError.tooManyRequests
        ]
        let error = error as NSError
        return error.domain != NSError.Constants.domain || !refusals.contains(error.code)
    }

    /// The server has answered, so it does not work on this message any more. It can still have saved it before something went wrong. Only a
    /// question that goes out after this answer can say that.
    static func isOver(after error: Error) -> Bool {
        (error as NSError).hasServerFailed
    }

    static func neverLeft(_ error: Error, seconds: TimeInterval) -> Bool {
        let error = error as NSError
        guard error.domain == NSURLErrorDomain else { return false }

        switch error.code {
        case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed, NSURLErrorSecureConnectionFailed:
            return true
        case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff, NSURLErrorCallIsActive:
            // Without a network this comes at once. Later it can also mean that the network went away in the middle of the request.
            return seconds < 1
        default:
            return false
        }
    }

    // MARK: - Search

    // A wrong "it is there" loses the message, and nobody sees it. That is worse than a message that comes two times. So all that Canvas
    // gives is compared, and what cannot be compared is never "sent".

    private enum Fit: Int, Comparable {
        case no, unknown, yes

        static func < (a: Fit, b: Fit) -> Bool { a.rawValue < b.rawValue }
    }

    /// The list of conversations has only the beginning of a text and no files. So each of these must still be read in full.
    /// - parameters:
    ///   - conversations: The newest ones that this person has written in.
    ///   - userID: The person who sends.
    ///   - serverClock: How far the clock of the server is before the one of the phone, in seconds.
    func candidates(in conversations: [APIConversation], userID: String, serverClock: TimeInterval) -> [APIConversation] {
        conversations.filter { conversation in
            isSameSubject(conversation)
                && isAfterStart(conversation.last_authored_message_at, serverClock: serverClock)
                // The person can have written once more in it since, for example on a computer. Then the list shows that text.
                && (isBeginning(conversation.last_authored_message) || conversation.message_count > 1)
                && fitOfReceivers(conversation.audience, userID: userID) != .no
        }
    }

    /// - returns: False if there can be more messages from after the start than this list has.
    func isComplete(_ conversations: [APIConversation], limit: Int, serverClock: TimeInterval) -> Bool {
        guard conversations.count >= limit, let oldest = conversations.last else { return true }
        return !isAfterStart(oldest.last_authored_message_at, serverClock: serverClock)
    }

    /// - parameters:
    ///   - conversation: In full, the one that this message answers.
    /// - returns: The IDs of the messages only if the outcome is `sent`. None of them can stand for another answer then.
    func search(
        inAnswered conversation: APIConversation,
        userID: String,
        serverClock: TimeInterval
    ) -> (outcome: Outcome, messageIDs: [String]) {
        let found = (conversation.messages ?? [])
            .filter { otherMessageIDs?.contains($0.id.value) != true }
            .map { message in
                // Canvas can add people to an answer, so other receivers do not make it another message.
                let isForReceivers = fitOfReceivers(message.participating_user_ids, userID: userID) == .yes
                return (message, fit: min(fit(of: message, userID: userID, serverClock: serverClock), isForReceivers ? .yes : .unknown))
            }
            .filter { $0.fit != .no }
            .sorted { $0.0.created_at < $1.0.created_at }
        let ids = found.map(\.0.id.value)
        let settled = countOfTakenOnes(before: conversation.messages ?? [], userID: userID, serverClock: serverClock)
        let before = max(0, (twinsBefore ?? 0) - settled)
        let twins = before + (twinsAfter ?? 0)
        guard twins > 0 else {
            let outcome = outcome(of: found.map(\.fit))
            return (outcome, outcome == .sent ? ids : [])
        }
        if found.isEmpty { return (.notSent, []) }
        // With fewer than went out, nobody knows which one is missing.
        let own = sendCount ?? 1
        guard found.allSatisfy({ $0.fit == .yes }), found.count == own + twins else { return (.unclear, []) }
        return (.sent, Array(ids[before..<before + own]))
    }

    /// The message of an equal answer that went out some time ago is from before the start of this one. The search does not find it, so it must
    /// not wait for it either.
    /// - returns: For how many of `takenEqualOnes` there is such a message.
    private func countOfTakenOnes(before messages: [APIConversationMessage], userID: String, serverClock: TimeInterval) -> Int {
        var earlier = messages.filter {
            !isAfterStart($0.created_at, serverClock: serverClock) && otherMessageIDs?.contains($0.id.value) != true
                && fitOfReceivers($0.participating_user_ids, userID: userID) == .yes
        }
        let starts = (takenEqualOnes ?? [:]).sorted { $0.key < $1.key }.flatMap { Array(repeating: $0.key, count: $0.value) }
        return starts.filter { start in
            guard let index = earlier.firstIndex(where: { fit(of: $0, userID: userID, serverClock: serverClock, from: start) == .yes }) else { return false }
            earlier.remove(at: index)
            return true
        }.count
    }

    func outcome(inAnswered conversation: APIConversation, userID: String, serverClock: TimeInterval) -> Outcome {
        search(inAnswered: conversation, userID: userID, serverClock: serverClock).outcome
    }

    /// - parameters:
    ///   - candidates: In full.
    ///   - isComplete: False if there can be more of them.
    func outcome(inNew candidates: [APIConversation], isComplete: Bool, userID: String, serverClock: TimeInterval) -> Outcome {
        let found = candidates.map { ($0, fit(ofNew: $0, userID: userID, serverClock: serverClock)) }.filter { $0.1 != .no }

        if found.isEmpty { return isComplete ? .notSent : .unclear }
        guard parameters.bulkMessage else { return outcome(of: found.map(\.1)) }
        guard found.allSatisfy({ $0.1 == .yes }) else { return .unclear }

        let reached = Set(found.flatMap { $0.0.audience ?? [] }.map(\.value))
        // Canvas sends nothing to the person who writes.
        let missing = parameters.recipientIDs.filter { !reached.contains($0) && $0 != userID }
        if missing.isEmpty { return .sent }
        return isComplete ? .missing(recipientIDs: missing) : .unclear
    }

    /// If more messages fit than the person has sent, one of them can be another one.
    private func outcome(of fits: [Fit]) -> Outcome {
        if fits.isEmpty { return .notSent }
        return fits.allSatisfy { $0 == .yes } && fits.count <= sendCount ?? 1 ? .sent : .unclear
    }

    // MARK: - Compare

    private func fit(ofNew conversation: APIConversation, userID: String, serverClock: TimeInterval) -> Fit {
        guard isSameSubject(conversation) else { return .no }
        let fitOfMessage = (conversation.messages ?? [])
            .map { message in
                min(
                    fit(of: message, userID: userID, serverClock: serverClock),
                    Self.fit(of: (message.forwarded_messages ?? []).map(\.id.value), to: parameters.includedMessages ?? [])
                )
            }
            .max()
        return min(fitOfMessage ?? .no, fitOfReceivers(conversation.audience, userID: userID))
    }

    /// - parameters:
    ///   - start: Nil for the one of this attempt.
    private func fit(of message: APIConversationMessage, userID: String, serverClock: TimeInterval, from start: Date? = nil) -> Fit {
        guard message.author_id.value == userID,
              isAfterStart(message.created_at, serverClock: serverClock, start: start),
              Self.plain(message.body) == Self.plain(parameters.body)
        else { return .no }
        let fileIDs = (message.attachments ?? []).map(\.id.value)
        // Canvas can leave a file out. It is the message all the same, but the person must hear of it before the app sends once more.
        if Set(fileIDs).isStrictSubset(of: parameters.attachmentIDs) { return .unknown }
        return Self.fit(of: fileIDs, to: parameters.attachmentIDs)
    }

    /// The same number with other IDs can be the same things: a server that is made of parts can write one ID in two ways.
    private static func fit(of ids: [String], to own: [String]) -> Fit {
        if Set(ids) == Set(own) { return .yes }
        return ids.count == own.count ? .unknown : .no
    }

    private func isSameSubject(_ conversation: APIConversation) -> Bool {
        Self.plain(conversation.subject ?? "") == Self.plain(parameters.subject)
    }

    private func fitOfReceivers(_ people: [ID]?, userID: String) -> Fit {
        // A receiver can be a whole group, for example all teachers of a course.
        guard let people, parameters.recipientIDs.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return .unknown }
        // Canvas does not always name the person who sends.
        let reached = Set(people.map(\.value)).subtracting([userID])
        let receivers = Set(parameters.recipientIDs).subtracting([userID])

        if parameters.bulkMessage { return reached.count == 1 && reached.isSubset(of: receivers) ? .yes : .no }
        if reached == receivers { return .yes }
        // Canvas leaves out a person to whom this one may not write, and does not say it.
        return !reached.isEmpty && reached.isSubset(of: receivers) ? .unknown : .no
    }

    private func isAfterStart(_ date: Date?, serverClock: TimeInterval, start: Date? = nil) -> Bool {
        guard let date else { return false }
        // The server writes whole seconds, and the difference of the clocks is known to some seconds only.
        return date >= (start ?? startedAt).addingTimeInterval(serverClock - 5)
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
