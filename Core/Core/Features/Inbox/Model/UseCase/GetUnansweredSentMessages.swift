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

import CoreData

/// Canvas gives a message that nobody has answered only in the list "Sent". The filter "All" must have it too, or the message seems to be lost.
///
/// All comes from the answer of the server, so it is the same on each phone, also for messages from the web.
final class GetUnansweredSentMessages: APIUseCase {
    typealias Model = InboxMessageListItem

    /// The app has sent something, so the list can have a new row.
    static let didSend = Notification.Name("GetUnansweredSentMessages.didSend")
    private static let limit = 50
    private static let cacheKeyStart = "inbox/unanswered"

    let context: Context?
    private let currentUserID: String

    init(context: Context?, currentUserID: String) {
        self.context = context
        self.currentUserID = currentUserID
    }

    /// The beginning is the one of `GetInboxMessageList`, which deletes them together.
    var cacheKey: String? { "\(Self.cacheKeyStart)?contextCode=\(context?.canvasContextID ?? "all")" }

    var request: GetConversationsRequest {
        GetConversationsRequest(include: [.participant_avatars], perPage: Self.limit, scope: .sent, filter: context?.canvasContextID)
    }

    var scope: Scope {
        Scope(
            predicate: NSCompoundPredicate(andPredicateWithSubpredicates: [
                InboxMessageScope.inbox.messageFilter,
                context.inboxMessageFilter,
                NSPredicate(format: "%K == YES", #keyPath(InboxMessageListItem.isSent))
            ]),
            order: []
        )
    }

    /// After a send, the saved answers are old for each filter and not only for the one on the screen. It is in the database of the person who has
    /// sent the message, so it also counts if no list is open, or if the download at night has another account open.
    static func forgetAnswers(in client: NSManagedObjectContext) {
        let entries: [TTL] = client.fetch(NSPredicate(format: "%K BEGINSWITH %@", #keyPath(TTL.key), cacheKeyStart))
        client.delete(entries)
    }

    func write(response: [APIConversation]?, urlResponse: URLResponse?, to client: NSManagedObjectContext) {
        guard let response else { return }
        let conversations = UnansweredMessages.forAll(in: response, isComplete: response.count < Self.limit)

        let ids = Set(conversations.map(\.id.value))
        let old: [InboxMessageListItem] = client.fetch(scope: scope)
        client.delete(old.filter { !ids.contains($0.messageId) })

        for conversation in conversations {
            // Somebody has answered in the meantime, and the list "All" of the server knows it already.
            if isNormalRow(conversation.id.value, in: client) { continue }
            let row = InboxMessageListItem.save(
                conversation,
                currentUserID: currentUserID,
                isSent: true,
                contextFilter: context,
                scopeFilter: .inbox,
                in: client
            )
            // It is the person's own message, so it never counts as unread.
            row.state = .read
        }
    }

    private func isNormalRow(_ id: String, in client: NSManagedObjectContext) -> Bool {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            InboxMessageScope.inbox.messageFilter,
            context.inboxMessageFilter,
            NSPredicate(key: #keyPath(InboxMessageListItem.messageId), equals: id),
            NSPredicate(format: "%K == NO", #keyPath(InboxMessageListItem.isSent))
        ])
        let row: InboxMessageListItem? = client.first(scope: Scope(predicate: predicate, order: []))
        return row != nil
    }
}

/// Which messages without an answer stand under "All".
enum UnansweredMessages {

    /// A message to this many conversations stands only under "Sent". So many rows of the person's own message would push new ones of
    /// others down.
    static let countOfMany = 4
    /// The messages of one send go out one after the other.
    private static let longestPause: TimeInterval = 600

    private struct Text: Hashable {
        let subject: String?
        /// Canvas gives only the first 100 signs.
        let beginning: String?
    }

    /// - parameters:
    ///   - sent: The newest sent messages, also those with an answer. They still belong to their send.
    ///   - isComplete: False if there can be older ones.
    static func forAll(in sent: [APIConversation], isComplete: Bool) -> [APIConversation] {
        let dated = sent.compactMap { conversation in conversation.last_authored_message_at.map { (conversation: conversation, date: $0) } }
        let oldestDate = dated.map(\.date).min()

        return Dictionary(grouping: dated) { Text(subject: $0.conversation.subject, beginning: $0.conversation.last_authored_message) }
            .values
            .flatMap { sends(of: $0) }
            .filter { send in
                guard send.count < countOfMany else { return false }
                // The rest of this send can be older than the list goes. Then nobody knows how many there are.
                guard !isComplete, let first = send.map(\.date).min(), let oldestDate else { return true }
                return first.timeIntervalSince(oldestDate) > longestPause
            }
            .joined()
            .map(\.conversation)
            // For the person who has sent it, Canvas sets this date with the first answer.
            .filter { $0.last_message_at == nil }
    }

    /// The same text at another time is another send.
    private static func sends(
        of messages: [(conversation: APIConversation, date: Date)]
    ) -> [[(conversation: APIConversation, date: Date)]] {
        messages.sorted { $0.date > $1.date }.reduce(into: []) { sends, message in
            if let last = sends.last?.last, last.date.timeIntervalSince(message.date) <= longestPause {
                sends[sends.count - 1].append(message)
            } else {
                sends.append([message])
            }
        }
    }
}
