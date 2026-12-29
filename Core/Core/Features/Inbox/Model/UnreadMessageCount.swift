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

import Combine
import CoreData
import UIKit

/// The number on the tab of the messages. Only the server knows it: the list has not loaded all rows, and it can have a filter.
///
/// What the person does here counts at once, see `TabBarMessageCountUpdater`. The server hears of it a moment later, and an answer from before
/// that would put the old number back.
public final class UnreadMessageCount {
    public static let shared = UnreadMessageCount()

    /// A change can end without an answer, for example with the account. It must not stop the number for ever.
    private static let longestChange: TimeInterval = 60

    private var changesOnTheirWay: [Foundation.UUID: Date] = [:]
    private var newestQuestion = Foundation.UUID()
    private var countedSession: LoginSession?
    private var appSubscription: AnyCancellable?

    init() {
        // Somebody can have written while the app was away, or the person has read it on another device.
        appSubscription = NotificationCenter.default
            .publisher(for: UIApplication.willEnterForegroundNotification)
            // The network of the phone is often not there yet in the first moment.
            .delay(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                if self?.countedSession != nil { self?.ask() }
            }
    }

    /// An answer for the person before counts no more.
    func personDidChange() {
        countedSession = nil
        newestQuestion = Foundation.UUID()
    }

    /// Call it on the main thread. Without an answer the number stays.
    public func ask(env: AppEnvironment = .shared) {
        // The download at night can have another account open. Its number is not for this person.
        guard let session = env.sessionOnScreen, session == env.currentSession else { return }
        if session != countedSession {
            // The number of the person before must not stay, and without a network the saved rows are all that the phone knows.
            countedSession = session
            TabBarBadgeCounts.unreadMessageCount = countSavedRows(in: env.database.viewContext)
        }
        let question = Foundation.UUID()
        newestQuestion = question
        env.api.makeRequest(GetConversationsUnreadCountRequest()) { [weak self] response, _, _ in
            performUIUpdate {
                guard let self, let response, question == self.newestQuestion, !self.isChangeOnItsWay, env.sessionOnScreen == session else { return }
                TabBarBadgeCounts.unreadMessageCount = response.unread_count
            }
        }
    }

    /// The person has made a conversation read or unread, and the server gets it now.
    /// - returns: Call it when the server has answered.
    func changeWillGoOut(env: AppEnvironment = .shared) -> () -> Void {
        let id = Foundation.UUID()
        changesOnTheirWay[id] = Clock.now
        return { [weak self] in
            performUIUpdate {
                guard let self else { return }
                self.changesOnTheirWay[id] = nil
                if !self.isChangeOnItsWay { self.ask(env: env) }
            }
        }
    }

    private var isChangeOnItsWay: Bool {
        changesOnTheirWay = changesOnTheirWay.filter { Clock.now.timeIntervalSince($0.value) < Self.longestChange }
        return !changesOnTheirWay.isEmpty
    }

    private func countSavedRows(in client: NSManagedObjectContext) -> UInt {
        let rows: [InboxMessageListItem] = client.fetch(NSCompoundPredicate(andPredicateWithSubpredicates: [
            InboxMessageScope.inbox.messageFilter,
            Optional<Context>.none.inboxMessageFilter
        ]))
        return UInt(rows.filter { $0.state == .unread }.count)
    }
}
