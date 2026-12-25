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

import Foundation

public struct InboxMessageListItemViewModel: Identifiable, Equatable {
    public let id: String
    public let participantName: String
    public let date: String
    public let title: String
    public let message: String
    public let avatar: InboxMessageAvatar
    public let isStarred: Bool
    public let state: ConversationWorkflowState
    public let isMarkAsReadActionAvailable: Bool
    public let isArchiveActionAvailable: Bool
    /// The page of the message has no button for the archive then.
    let isUnansweredUnderAll: Bool
    public let hasAttachment: Bool
    public let a11yLabel: String
    /// Set for a message that waits on this phone. The others come from the server.
    let draftState: DraftState?

    enum DraftState: Equatable {
        case draft
        /// A message to many families is on its way.
        case sending(number: Int, count: Int)
        /// Nothing goes out now, and some families lack it.
        case partlySent(number: Int, count: Int)
        /// The server has not answered, and the message can still arrive.
        case waiting
        /// The app does not know whether the server has the message.
        case maybeSent
        /// The person has pressed the button to send, and it did not go out.
        case notSent

        var title: String {
            switch self {
            case .draft: String(localized: "Draft", bundle: .core, comment: "A message that is not sent yet")
            case .sending(let number, let count): String(localized: "Sending \(number) of \(count)", bundle: .core)
            case .partlySent(let number, let count):
                String(localized: "Sent to \(number) of \(count)", bundle: .core, comment: "How many of the receivers have got a message")
            case .waiting: String(localized: "Waiting for an answer", bundle: .core)
            case .maybeSent: String(localized: "May already have been sent", bundle: .core)
            case .notSent: String(localized: "Not Sent", bundle: .core, comment: "A message that the app could not send")
            }
        }
    }

    public init(message: InboxMessageListItem) {
        self.id = message.id
        self.participantName = message.participantName
        self.date = message.date
        self.title = message.title
        self.message = message.message
        self.avatar = message.avatar
        self.isStarred = message.isStarred
        self.state = message.state
        self.isMarkAsReadActionAvailable = message.isMarkAsReadActionAvailable
        self.isArchiveActionAvailable = message.isArchiveActionAvailable
        self.isUnansweredUnderAll = message.isUnansweredUnderAll
        self.hasAttachment = message.hasAttachment
        self.draftState = nil
        self.a11yLabel = {
            String([message.title,
                    message.message,
                    message.participantName,
                    message.date,
                    message.isStarred ? String(localized: "Starred", bundle: .core) : nil,
                    message.state == .unread ? String(localized: "Unread", bundle: .core) : nil,
                    message.hasAttachment ? String(localized: "Attachments available", bundle: .core) : nil
                   ].joined(separator: ","))
        }()
    }

    /// - parameters:
    ///   - isSending: The app sends it at this moment.
    init(draft: MessageDraft, isSending: Bool = false) {
        let recipients = draft.content.recipients
        let state: DraftState = if isSending, let progress = draft.deliveries?.progress {
            .sending(number: progress.number, count: progress.count)
        } else {
            switch draft.state {
            case .draft: .draft
            case .waiting: .waiting
            case .maybeSent: .maybeSent
            case .notSent:
                if draft.canBeOnServer, let deliveries = draft.deliveries {
                    .partlySent(number: deliveries.filter { $0.state == .sent }.count, count: deliveries.count)
                } else {
                    .notSent
                }
            }
        }
        id = draft.id
        participantName = recipients.isEmpty
            ? String(localized: "No recipients", bundle: .core)
            : recipients.map(\.displayName).joined(separator: ", ")
        date = draft.changedAt.relativeDateOnlyString
        title = draft.content.subject.nilIfEmpty ?? String(localized: "[No Subject]", bundle: .core)
        message = draft.ownText
        avatar = if let recipient = recipients.first, recipients.count == 1, recipient.ids.count == 1, recipient.groupID == nil {
            .individual(name: recipient.displayName, profileImageURL: recipient.avatarURL)
        } else {
            .group
        }
        isStarred = false
        self.state = .read
        isMarkAsReadActionAvailable = false
        isArchiveActionAvailable = false
        isUnansweredUnderAll = false
        hasAttachment = !draft.attachments.isEmpty
        draftState = state
        a11yLabel = [
            state.title,
            participantName,
            title,
            message.nilIfEmpty,
            date,
            hasAttachment ? String(localized: "Attachments available", bundle: .core) : nil
        ].compactMap { $0 }.joined(separator: ", ")
    }
}
