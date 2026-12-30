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

public class GetInboxMessageList: CollectionUseCase {
    public typealias Model = InboxMessageListItem
    public typealias Response = [APIConversation]

    /// With its order in it. An older version of the app has saved the rows in another one, and they must load once after its update.
    public var cacheKey: String? { "inbox/\(messageScope.rawValue)?order=canvas&contextCode=\(context?.canvasContextID ?? "all")" }
    public var request: GetConversationsRequest {
        GetConversationsRequest(include: [.participant_avatars],
                                perPage: 20,
                                scope: messageScope.apiScope,
                                filter: context?.canvasContextID)
    }
    public var scope: Scope {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            messageScope.messageFilter,
            context.inboxMessageFilter
        ])
        let order = [
            NSSortDescriptor(key: #keyPath(InboxMessageListItem.dateRaw), ascending: false)
        ]
        return Scope(predicate: predicate, order: order)
    }

    public var messageScope: InboxMessageScope = .inbox
    public var context: Context?
    private let currentUserId: String
    /// Who has asked, and when, for an answer that does not say it itself. Set it before a next page is asked for: the list can be open for an hour,
    /// and with the time of the first page, an own answer that the person has deleted since would come back.
    var question = ConversationNews.Question(of: nil)

    public init(currentUserId: String) {
        self.currentUserId = currentUserId
    }

    public func makeRequest(environment: AppEnvironment, completionHandler: @escaping RequestCallback) {
        // With the answer and not in this object, because a next page can be asked for before the answer is here.
        let question = ConversationNews.Question(of: environment.currentSession)
        environment.api.makeRequest(request) { response, urlResponse, error in
            let conversations = response?.map { conversation in
                var conversation = conversation
                conversation.question = question
                return conversation
            }
            completionHandler(conversations, urlResponse, error)
        }
    }

    /// The sent messages without an answer are not in this answer of the server, see `GetUnansweredSentMessages`. So they stay.
    public func reset(context client: NSManagedObjectContext) {
        let rows: [InboxMessageListItem] = client.fetch(scope: scope)
        client.delete(rows.filter { !$0.isUnansweredUnderAll })
    }

    public func write(response: [APIConversation]?, urlResponse: URLResponse?, to client: NSManagedObjectContext) {
        guard let response = response else { return }

        for apiEntity in response {
            let row = InboxMessageListItem.save(apiEntity,
                                                currentUserID: currentUserId,
                                                isSent: messageScope == .sent,
                                                contextFilter: context,
                                                scopeFilter: messageScope,
                                                in: client)
            // An own answer can have arrived while this question was on its way.
            let own = ConversationNews.shared.ownTextToKeep(
                in: apiEntity.id.value,
                after: apiEntity.question ?? question,
                lastAuthoredAt: apiEntity.last_authored_message_at
            )
            if let own {
                row.message = own.text
                row.shownDateRaw = own.date
                if row.isSent { row.dateRaw = own.date }
            }
        }
    }

    public func invalidateCaches(in context: NSManagedObjectContext) {
        let predicate = NSPredicate(format: "%K BEGINSWITH 'inbox/'", #keyPath(TTL.key))
        let cacheEntries: [TTL] = context.fetch(predicate)
        context.delete(cacheEntries)
        try? context.save()
    }
}
