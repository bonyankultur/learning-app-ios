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

/// Brings the newest rows into a list that somebody is looking at.
///
/// `GetInboxMessageList` deletes all rows first. Somebody who has loaded older ones would lose them at each new message.
final class GetNewestInboxMessages: UseCase {
    typealias Model = InboxMessageListItem
    typealias Response = [APIConversation]

    private static let rowsOnAPage = 20
    /// The clock of the phone is not exactly the one of the server.
    private static let clockError: TimeInterval = 5

    /// More has come than one page has. The rows between it and the saved ones are missing, so the whole list must load again.
    private(set) var hasGap = false
    var cacheKey: String? { nil }
    var scope: Scope { list.scope }

    private let list: GetInboxMessageList
    private let mayWrite: (@escaping (Bool) -> Void) -> Void
    private var askedAt = Clock.now
    private var question = ConversationNews.Question(of: nil)

    /// - parameters:
    ///   - mayWrite: Answers when no row can move under a finger, or with false if the person is not at the newest row any more.
    init(list: GetInboxMessageList, mayWrite: @escaping (@escaping (Bool) -> Void) -> Void) {
        self.list = list
        self.mayWrite = mayWrite
    }

    func makeRequest(environment: AppEnvironment, completionHandler: @escaping RequestCallback) {
        askedAt = Clock.now
        question = .init(of: environment.currentSession)
        environment.api.makeRequest(list.request) { [mayWrite] response, urlResponse, error in
            guard error == nil, response != nil else {
                return completionHandler(nil, urlResponse, error ?? NSError.internalError())
            }
            performUIUpdate {
                mayWrite { isAllowed in
                    completionHandler(response, urlResponse, isAllowed ? nil : NSError.internalError())
                }
            }
        }
    }

    func write(response: [APIConversation]?, urlResponse: URLResponse?, to client: NSManagedObjectContext) {
        guard let response else { return }
        let rows: [InboxMessageListItem] = client.fetch(scope: scope)
        let rowsOfServer = rows.filter { !$0.isUnansweredUnderAll }
        let isWholeList = response.count < Self.rowsOnAPage
        hasGap = !isWholeList && !rowsOfServer.isEmpty && !hasUnchangedRow(in: response, rows: rowsOfServer)
        if hasGap { return }

        // An own answer can have arrived while this question was on its way. The answer of the server does not know it.
        let changedSince = askedAt.addingTimeInterval(-Self.clockError)
        let newerHere = rows
            .filter { $0.dateRaw.map { $0 > changedSince } == true }
            .reduce(into: [String: (text: String, date: Date?)]()) { $0[$1.messageId] = ($1.message, $1.dateRaw) }
        // The same goes for what the person has read or put into the archive.
        let statesHere = response.reduce(into: [String: ConversationWorkflowState]()) {
            $0[$1.id.value] = ConversationNews.shared.stateToKeep(in: $1.id.value, after: question)
        }

        list.write(response: response.filter { belongsToList(statesHere[$0.id.value]) }, urlResponse: urlResponse, to: client)

        let answeredIDs = Set(response.map(\.id.value))
        let answered: [InboxMessageListItem] = client.fetch(scope: scope).filter { answeredIDs.contains($0.messageId) }
        for row in answered {
            if let state = statesHere[row.messageId] { row.state = state }
            guard let newer = newerHere[row.messageId], let date = newer.date, date > row.dateRaw ?? .distantPast else { continue }
            row.message = newer.text
            row.dateRaw = date
        }
        // Only the whole list says what has gone. For the author of an answer, Canvas leaves the conversation where it was, but the row here has
        // the date of the answer. So its place in the answer of the server cannot be known from its date.
        if isWholeList {
            client.delete(rowsOfServer.filter { !answeredIDs.contains($0.messageId) && newerHere[$0.messageId] == nil })
        }
    }

    /// The server has all rows down to such a one in its answer, and the saved ones go on from there. Without one, some can be missing between
    /// them. A conversation that is only known is not enough: somebody can have written in it, and then it comes from far below.
    private func hasUnchangedRow(in response: [APIConversation], rows: [InboxMessageListItem]) -> Bool {
        let dates = rows.reduce(into: [String: Date]()) { $0[$1.messageId] = $1.dateRaw }
        return response.contains { conversation in
            let date = list.messageScope == .sent
                ? conversation.last_authored_message_at ?? conversation.last_message_at
                : [conversation.last_message_at, conversation.last_authored_message_at].compactMap { $0 }.max()
            return date != nil && dates[conversation.id.value] == date
        }
    }

    /// - parameters:
    ///   - stateHere: Nil if the server knows it better.
    private func belongsToList(_ stateHere: ConversationWorkflowState?) -> Bool {
        guard let stateHere else { return true }
        switch list.messageScope {
        case .inbox, .unread: return stateHere != .archived
        case .archived: return stateHere == .archived
        case .starred, .sent: return true
        }
    }
}
