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

    /// - parameters:
    ///   - mayWrite: Answers when no row can move under a finger, or with false if the person is not at the newest row any more.
    init(list: GetInboxMessageList, mayWrite: @escaping (@escaping (Bool) -> Void) -> Void) {
        self.list = list
        self.mayWrite = mayWrite
    }

    func makeRequest(environment: AppEnvironment, completionHandler: @escaping RequestCallback) {
        askedAt = Clock.now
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
        let answeredIDs = Set(response.map(\.id.value))
        let isWholeList = response.count < Self.rowsOnAPage
        let rowsOfServer = rows.filter { !$0.isUnansweredUnderAll }
        hasGap = !isWholeList && !rowsOfServer.isEmpty && !rowsOfServer.contains { answeredIDs.contains($0.messageId) }
        if hasGap { return }

        // An own answer can have arrived while this question was on its way. The answer of the server does not know it.
        let changedSince = askedAt.addingTimeInterval(-Self.clockError)
        let newerHere = rows
            .filter { $0.dateRaw.map { $0 > changedSince } == true }
            .reduce(into: [String: (text: String, date: Date?)]()) { $0[$1.messageId] = ($1.message, $1.dateRaw) }

        list.write(response: response, urlResponse: urlResponse, to: client)

        let answered: [InboxMessageListItem] = client.fetch(scope: scope).filter { answeredIDs.contains($0.messageId) }
        let oldestDate = answered.compactMap(\.dateRaw).min()
        for row in answered {
            guard let newer = newerHere[row.messageId], let date = newer.date, date > row.dateRaw ?? .distantPast else { continue }
            row.message = newer.text
            row.dateRaw = date
        }
        // Between the newest and the oldest row of the answer nothing is missing. What is not in it has gone, for example into the archive.
        client.delete(rowsOfServer.filter { row in
            guard !answeredIDs.contains(row.messageId), newerHere[row.messageId] == nil else { return false }
            return isWholeList || (row.dateRaw ?? .distantPast) > (oldestDate ?? .distantFuture)
        })
    }
}
