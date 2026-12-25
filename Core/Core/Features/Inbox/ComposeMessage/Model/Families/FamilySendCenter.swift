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
import UIKit

/// Goes on with a message to many families after its page has closed. The row in the list shows how far it is.
///
/// It lives as long as the app. After the app was killed nothing goes out by itself: the person opens the draft and goes on.
final class FamilySendCenter {
    static let shared = FamilySendCenter()

    private var running: [String: FamilySender] = [:]

    func isRunning(_ draftID: String) -> Bool {
        running[draftID] != nil
    }

    /// - parameters:
    ///   - draft: As it is on the phone. Nobody can change it while it is here.
    func take(_ sender: FamilySender, of draft: MessageDraft, owner: LoginSession, store: MessageDraftStore, env: AppEnvironment) {
        running[draft.id] = sender
        let save = { [weak self] (deliveries: [MessageDelivery]) in
            var draft = draft
            draft.deliveries = deliveries
            // After a logout, or after "Delete", the draft must not come back.
            guard store.drafts(of: owner).contains(where: { $0.id == draft.id }) else {
                self?.stop(draft.id)
                return
            }
            try? store.save(draft, of: owner)
        }
        sender.report(
            didChange: save,
            didEnd: { [weak self] outcome in
                self?.running[draft.id] = nil
                guard outcome == .all else { return NotificationCenter.default.post(name: MessageDraftStore.didChange, object: nil) }
                store.remove(draft.id, of: owner)
                guard env.sessionOnScreen == owner else { return }
                env.topViewController?.snackBarOnScreen().showSent(
                    FamilySender.textOfSuccess(sender.deliveries),
                    leftOutCount: store.leftOutCount(ofDraft: draft.id, of: owner)
                )
            }
        )
        NotificationCenter.default.post(name: MessageDraftStore.didChange, object: nil)
    }

    /// The person has opened the message again, so its page goes on with it.
    func giveBack(_ draftID: String) -> FamilySender? {
        running.removeValue(forKey: draftID)
    }

    func stop(_ draftID: String) {
        running.removeValue(forKey: draftID)?.stop()
    }
}

extension FamilySender {

    static func textOfSuccess(_ deliveries: [MessageDelivery]) -> String {
        let count = deliveries.filter { $0.target.isFamily }.count
        let text = count < 2
            ? String(localized: "Message sent", bundle: .core)
            : String(localized: "The message was sent to \(count) students and their guardians", bundle: .core)
        return textOfSuccess(text, conversationCount: deliveries.count)
    }

    /// So many messages are not under "All", see `UnansweredMessages`. Without a word, they would seem to be lost.
    static func textOfSuccess(
        _ text: String = String(localized: "Message sent", bundle: .core),
        conversationCount: Int
    ) -> String {
        guard conversationCount >= UnansweredMessages.countOfMany else { return text }
        let filter = InboxMessageScope.sent.localizedName
        return String(localized: "\(text). You can find it under \(filter).", bundle: .core, comment: "A message was sent, and the name of the list")
    }
}

extension [MessageDelivery] {
    /// Which one goes out now, and of how many.
    var progress: (number: Int, count: Int) {
        (Swift.min(filter { $0.state == .sent }.count + 1, count), count)
    }
}
