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

/// A message that is not sent, as it waits on the phone.
struct MessageDraft: Codable {

    /// Whose message it is. It may go out only as this account.
    struct Owner: Codable {
        let baseURL: URL
        let userID: String
        let masquerader: URL?

        init(session: LoginSession) {
            baseURL = session.baseURL
            userID = session.userID
            masquerader = session.masquerader
        }

        /// The view of a child is not a login. Its messages end with the login of the parent.
        func belongs(to session: LoginSession) -> Bool {
            let isSame = baseURL == session.baseURL && userID == session.userID && masquerader == session.masquerader
            let person = session.baseURL.appendingPathComponent("users").appendingPathComponent(session.userID)
            return isSame || (session.masquerader == nil && masquerader == person)
        }
    }

    enum Kind: String, Codable {
        case new, reply, replyAll, forward
    }

    struct Content: Codable, Equatable {
        var context: Context?
        var contextName: String?
        var recipients: [Recipient] = []
        var subject = ""
        var text = ""
    }

    struct Attachment: Codable, Equatable {
        let name: String
        let size: Int
        let mimeClass: String?
        let contentType: String?
        /// The place inside the folder of the draft. It stays until the message has arrived with this file. Nil if there was no moment to
        /// make it, or if the file came from Canvas.
        var copy: String?
        /// Nil if the file is not uploaded yet.
        var id: String?
        var url: URL?
        var thumbnailURL: URL?
        /// The person has chosen a file that they already had in Canvas. So it stays there when the draft goes away.
        var isFromCanvas: Bool
        /// Such a file must first be copied to the folder for messages, and that has not come to its end.
        var needsCopy = false
    }

    let id: String
    let owner: Owner
    let kind: Kind
    /// The conversation that this message answers or forwards.
    let conversationID: String?
    let messageID: String?
    let includedMessageIDs: [String]
    let disabledFields: DisabledMessageFieldOptions
    let alwaysShowRecipients: Bool
    let teacherOnly: Bool
    var changedAt: Date
    /// The person has pressed the button to send, and the app does not know that the server has the message.
    var isSendFailed: Bool
    var content: Content
    /// What the app had filled in by itself.
    var untouched: Content
    var signature: String
    var isIndividual: Bool
    /// The guardians that the teacher has added, by the ID of the pupil. Nil in a draft from the time when all guardians got each message.
    var addedGuardianIDs: [String: [String]]?
    /// Only in a draft of that time: the guardians that the teacher has taken away.
    var removedGuardianIDs: [String: [String]]?
    /// A draft of that time that was changed before the server has said who the guardians are.
    var receiversOfBefore: FamilyReceiversViewModel.DraftOfBefore?
    var attachments: [Attachment]
    /// Those without an answer. The last one belongs to `sentContent`, and the others can have an older text.
    var attempts: [SendAttempt]
    /// Set if the message goes to several families, as soon as the first one is on its way.
    var deliveries: [MessageDelivery]?
    var lastSentAt: Date?
    /// What the last send without an answer had in it.
    var sentContent: Content?
    /// The server has said that the message is not there, at a time when it was no longer expected.
    var isKnownMissing: Bool?
    /// The message `messageID` has arrived without these files. They wait there, and not in the list of the drafts.
    var hasOnlyLeftOutFiles: Bool?
    /// The draft of the message that has arrived without these files.
    var sentDraftID: String?

    enum State {
        case draft
        /// The message can still arrive.
        case waiting
        /// It is no longer expected, but the app does not know whether it is there.
        case maybeSent
        case notSent
    }

    /// How long a message can still arrive after the phone has got no answer.
    static let waitingTime: TimeInterval = 600

    var state: State {
        guard isSendFailed else { return .draft }
        if let missing = deliveries?.filter({ $0.state != .sent }) {
            return !missing.isEmpty && missing.allSatisfy(\.canStillArrive) ? .waiting : .notSent
        }
        guard isAsSent, let lastSentAt else { return .notSent }
        if (0..<Self.waitingTime).contains(Clock.now.timeIntervalSince(lastSentAt)) { return .waiting }
        return isKnownMissing == true ? .notSent : .maybeSent
    }

    /// The person has changed nothing since the last send. If the server has that message, this draft has nothing more to say.
    var isAsSent: Bool {
        guard content == sentContent, let lastAttempt = attempts.last else { return false }
        return attachments.allSatisfy { $0.id != nil }
            && Set(lastAttempt.parameters.attachmentIDs) == Set(attachments.compactMap(\.id))
    }

    /// The server can have it, or a part of the receivers. Then its files must stay there.
    var canBeOnServer: Bool {
        !attempts.isEmpty || deliveries?.contains(where: \.canBeOnServer) == true
    }

    /// Without the signature, for a row in a list.
    var ownText: String {
        let text = content.text.trimmed()
        guard !signature.isEmpty, text.hasSuffix(signature) else { return text }
        return String(text.dropLast(signature.count)).trimmed()
    }
}

#if DEBUG

extension MessageDraft {

    static func make(
        id: String = "1",
        session: LoginSession,
        kind: Kind = .new,
        conversationID: String? = nil,
        changedAt: Date = Clock.now,
        content: Content = Content(text: "some text"),
        attachments: [Attachment] = []
    ) -> MessageDraft {
        MessageDraft(
            id: id,
            owner: Owner(session: session),
            kind: kind,
            conversationID: conversationID,
            messageID: nil,
            includedMessageIDs: [],
            disabledFields: DisabledMessageFieldOptions(),
            alwaysShowRecipients: false,
            teacherOnly: false,
            changedAt: changedAt,
            isSendFailed: false,
            content: content,
            untouched: Content(),
            signature: "",
            isIndividual: false,
            attachments: attachments,
            attempts: []
        )
    }
}

#endif

extension MessageDraft.Kind {

    init(_ type: ComposeMessageOptions.MessageType) {
        switch type {
        case .new: self = .new
        case .reply: self = .reply
        case .replyAll: self = .replyAll
        case .forward: self = .forward
        }
    }
}
