//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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

public final class InboxMessageListItem: NSManagedObject {
    @NSManaged public var messageId: String
    @NSManaged public var participantName: String
    @NSManaged public var title: String
    @NSManaged public var message: String
    @NSManaged public var isStarred: Bool

    // MARK: Convertible Raw Properties

    /// The place in the list, see `date(of:isOwnTextFirst:)`.
    @NSManaged public var dateRaw: Date?
    /// The date of the text that the row shows. It can be the one of an own answer, which does not change the place. Nil in a row that an older
    /// version of the app has saved.
    @NSManaged public var shownDateRaw: Date?
    /** String value of `ConversationWorkflowState` cases. */
    @NSManaged public var stateRaw: String
    @NSManaged public var avatarNameRaw: String?
    @NSManaged public var avatarURLRaw: URL?

    // MARK: Local Helper Properties

    @NSManaged public var hasAttachment: Bool
    @NSManaged public var isSent: Bool
    /** The context (course) filter that was used to download the message from API. */
    @NSManaged public var contextFilter: String?
    /** The scope (all, unread, starred...) filter that was used to download the message from API. */
    @NSManaged public var scopeFilter: String

    // MARK: - Helper Properties

    /// The person has just written in this conversation. The rows of all filters say so at once, and nobody has to pull the list down for it.
    ///
    /// The row stays where it is, except under "Sent", see `date(of:isOwnTextFirst:)`.
    /// - parameters:
    ///   - personID: Whose answer it is, see `ConversationNews`.
    static func didWrite(_ text: String, at date: Date, in conversationID: String, of personID: String? = nil, client: NSManagedObjectContext) {
        let rows: [InboxMessageListItem] = client.fetch(NSPredicate(format: "%K == %@", #keyPath(InboxMessageListItem.messageId), conversationID))
        // Canvas gives only the beginning of a text too.
        let shown = text.count > 100 ? String(text.prefix(100)) + "…" : text
        // Somebody can have written after that already.
        for row in rows where row.dateRaw.map({ $0 <= date }) ?? true {
            row.message = shown
            row.shownDateRaw = date
            if row.isSent { row.dateRaw = date }
        }
        // Also without a row: the page with it can be on its way.
        if let personID { ConversationNews.shared.didWrite(.init(text: shown, date: date), in: conversationID, of: personID) }
    }

    /// The place of a row in the list. It must be the one that Canvas gives the conversation, because the list comes in pages in that order. With
    /// another date, a conversation is in no page where the person looks for it, and it comes and goes with each load.
    ///
    /// For the author of an answer, Canvas leaves the conversation where it was. Only a message of somebody else moves it up.
    static func date(of conversation: APIConversation, isOwnTextFirst: Bool) -> Date? {
        isOwnTextFirst
            ? conversation.last_authored_message_at ?? conversation.last_message_at
            : conversation.last_message_at ?? conversation.last_authored_message_at
    }

    public var state: ConversationWorkflowState {
        get {
            ConversationWorkflowState(rawValue: stateRaw) ?? .unread
        }
        set {
            stateRaw = newValue.rawValue
        }
    }
    public var isMarkAsReadActionAvailable: Bool { state == .unread || state == .archived }
    public var isArchiveActionAvailable: Bool { state != .archived && !isSent }
    /// The person's own message. Canvas has it only in the list "Sent" until somebody answers.
    var isUnansweredUnderAll: Bool { isSent && scopeFilter == InboxMessageScope.inbox.rawValue }
    public var date: String { (shownDateRaw ?? dateRaw)?.relativeDateOnlyString ?? "" }
    public var avatar: InboxMessageAvatar {
        if let name = avatarNameRaw {
            return .individual(name: name, profileImageURL: avatarURLRaw)
        } else {
            return .group
        }
    }
    public var isUnread: Bool { state == .unread }

    // MARK: - CoreData Save

    @discardableResult
    public static func save(_ apiEntity: APIConversation,
                            currentUserID: String,
                            isSent: Bool,
                            contextFilter: Context?,
                            scopeFilter: InboxMessageScope,
                            in context: NSManagedObjectContext)
    -> InboxMessageListItem {
        let participants: [APIConversationParticipant] = {
            // The people who only wrote a forwarded message are not in the conversation.
            let audience = apiEntity.audience ?? []
            let authors = Set(apiEntity.messages?.flatMap(\.forwardedAuthorIDs) ?? []).subtracting(audience)
            let participants = apiEntity.participants.filter { $0.id.value == currentUserID || !authors.contains($0.id) }

            if participants.count > 1 {
                return participants.filter { $0.id.value != currentUserID }
            } else {
                return participants
            }
        }()
        let avatar = InboxMessageAvatar(participants: participants)

        let idPredicate = NSPredicate(format: "%K == %@", #keyPath(InboxMessageListItem.messageId), apiEntity.id.value)
        let contextPredicate = contextFilter.inboxMessageFilter
        let scopePredicate = scopeFilter.messageFilter
        let uniqueObjectPredicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            idPredicate,
            contextPredicate,
            scopePredicate
        ])
        let scope = Scope(predicate: uniqueObjectPredicate, order: [])

        let dbEntity: InboxMessageListItem = context.first(scope: scope) ?? context.insert()
        dbEntity.messageId = apiEntity.id.rawValue
        dbEntity.participantName = participants.names
        dbEntity.title = apiEntity.subject ?? ""
        // "Authored" is only what this person has written. An answer of somebody else belongs into every list but the one of the sent messages.
        let isOwnTextFirst = isSent || scopeFilter == .sent
        dbEntity.message = (isOwnTextFirst
            ? apiEntity.last_authored_message ?? apiEntity.last_message
            : apiEntity.last_message ?? apiEntity.last_authored_message) ?? ""
        dbEntity.isStarred = apiEntity.starred
        dbEntity.dateRaw = date(of: apiEntity, isOwnTextFirst: isOwnTextFirst)
        // The last message is the newest one, also if the person has written it.
        dbEntity.shownDateRaw = isOwnTextFirst
            ? dbEntity.dateRaw
            : [apiEntity.last_message_at, apiEntity.last_authored_message_at].compactMap { $0 }.max()
        dbEntity.stateRaw = apiEntity.workflow_state.rawValue
        dbEntity.isSent = isSent
        dbEntity.contextFilter = contextFilter?.canvasContextID
        dbEntity.scopeFilter = scopeFilter.rawValue
        let hasAttachment = apiEntity.properties?.contains(.attachments) ?? false
        let hasMediaObject = apiEntity.properties?.contains(.media_objects) ?? false
        dbEntity.hasAttachment = (hasAttachment || hasMediaObject)

        if case .individual(let name, let profileImageURL) = avatar {
            dbEntity.avatarNameRaw = name
            dbEntity.avatarURLRaw = profileImageURL
        }

        return dbEntity
    }
}

private extension APIConversationMessage {

    var forwardedAuthorIDs: [ID] {
        (forwarded_messages ?? []).flatMap { [$0.author_id] + $0.forwardedAuthorIDs }
    }
}

extension InboxMessageListItem: Identifiable {
    public var id: String { messageId }
}

#if DEBUG

public extension InboxMessageListItem {
    static func make(id: String = "0",
                     participantName: String = "Bob, Alice",
                     in context: NSManagedObjectContext)
    -> InboxMessageListItem {
        let mockObject: InboxMessageListItem = context.insert()
        mockObject.messageId = id
        mockObject.participantName = participantName
        mockObject.title = "Homework Feedback. Please read this as soon as possible as it's very important."
        mockObject.message = "Did you check my homework? It would be very iportant to get some feedback before the end of the week."
        mockObject.dateRaw = Date()
        mockObject.isStarred = true
        mockObject.stateRaw = ConversationWorkflowState.unread.rawValue
        mockObject.hasAttachment = true
        return mockObject
    }
}

public extension Array where Element == InboxMessageListItem {

    static func make(count: Int,
                     in context: NSManagedObjectContext)
    -> [InboxMessageListItem] {
        (0..<count).reduce(into: [], { partialResult, index in
            partialResult.append(.make(id: "\(index)", in: context))
        })
    }
}

#endif
