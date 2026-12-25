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

/// Canvas can leave a file out of a message and still say yes, for example if the person has deleted the file or moved it to another folder in
/// the meantime. Then the message has arrived, and only these files wait on the phone: as a draft that answers the message.
struct LeftOutFiles {
    /// The draft of the message, with the copies of its files.
    let draftID: String
    let attachments: [MessageDraft.Attachment]
    let owner: LoginSession
    let store: MessageDraftStore

    /// Compares what has arrived with what was sent. It must run before the draft of the message goes away.
    /// - parameters:
    ///   - conversation: The answer of the server. It has only the new message.
    func keep(after conversation: APIConversation, to parameters: MessageParameters) {
        // Without a list of files nobody knows. The answer for many single conversations has none.
        guard let message = conversation.messages?.first(where: { $0.author_id.value == owner.userID }), let arrived = message.attachments else {
            return
        }
        let arrivedIDs = Set(arrived.map(\.id.value))
        // A server that is made of parts can write one ID in two ways, so the number counts too.
        guard arrivedIDs.count < Set(parameters.attachmentIDs).count else { return }
        let missing = attachments.filter { attachment in
            guard let id = attachment.id else { return false }
            return parameters.attachmentIDs.contains(id) && !arrivedIDs.contains(id)
        }
        guard !missing.isEmpty else { return }

        let id = UUID.string
        // On a full phone this fails. The message has arrived all the same.
        try? store.save(draft(id, of: missing.map { waiting($0, in: id) }, for: message, in: conversation, parameters), of: owner)
    }

    /// With its copy the file goes out as a new one. Without a copy, the app takes the file from Canvas once more.
    private func waiting(_ attachment: MessageDraft.Attachment, in newID: String) -> MessageDraft.Attachment {
        var attachment = attachment
        attachment.copy = attachment.copy.flatMap { try? store.addCopy(of: store.url(ofCopy: $0, in: draftID, of: owner), to: newID, of: owner) }
        let hasCopy = attachment.copy != nil
        if hasCopy {
            attachment.id = nil
            attachment.url = nil
        }
        attachment.isFromCanvas = !hasCopy
        attachment.needsCopy = !hasCopy
        return attachment
    }

    private func draft(
        _ id: String,
        of files: [MessageDraft.Attachment],
        for message: APIConversationMessage,
        in conversation: APIConversation,
        _ parameters: MessageParameters
    ) -> MessageDraft {
        // Never all people of the conversation: the person can have left one out, and this goes out without a question.
        let receiverIDs = Set(message.participating_user_ids?.map(\.value) ?? parameters.recipientIDs).subtracting([owner.userID])
        let content = MessageDraft.Content(
            context: conversation.context_code.flatMap { Context(canvasContextID: $0) },
            contextName: conversation.context_name,
            recipients: conversation.participants
                .filter { receiverIDs.contains($0.id.value) }
                .map { Recipient(id: $0.id.value, name: $0.displayName, avatarURL: $0.avatar_url?.rawValue) },
            subject: parameters.subject
        )
        return MessageDraft(
            id: id,
            owner: .init(session: owner),
            kind: .reply,
            conversationID: conversation.id.value,
            messageID: message.id.value,
            includedMessageIDs: [],
            disabledFields: .init(
                contextDisabled: true,
                recipientsDisabled: true,
                subjectDisabled: true,
                messageDisabled: true,
                individualDisabled: true
            ),
            alwaysShowRecipients: true,
            teacherOnly: false,
            changedAt: Clock.now,
            isSendFailed: false,
            content: content,
            untouched: content,
            signature: "",
            isIndividual: false,
            attachments: files,
            attempts: [],
            hasOnlyLeftOutFiles: true,
            sentDraftID: draftID
        )
    }
}

extension MessageDraftStore {

    /// How many files a message has lost on its way.
    func leftOutCount(ofDraft id: String, of session: LoginSession) -> Int {
        // Each family has a conversation of its own, and there the same files are missing.
        drafts(of: session).filter { $0.sentDraftID == id }.map(\.attachments.count).max() ?? 0
    }
}

extension SnackBarViewModel {

    /// Most people do not open a message again after they have sent it. So the line says at once that a file is missing.
    /// - parameters:
    ///   - text: The line if all files are there.
    func showSent(_ text: String, leftOutCount: Int) {
        switch leftOutCount {
        // The name of the filter comes last, and it needs more time.
        case 0: showSnack(text, seconds: text.count > 60 ? 5 : nil)
        case 1: showSnack(String(localized: "The message was sent, but one file is missing", bundle: .core), seconds: 5)
        default: showSnack(String(localized: "The message was sent, but \(leftOutCount) files are missing", bundle: .core), seconds: 5)
        }
    }
}
