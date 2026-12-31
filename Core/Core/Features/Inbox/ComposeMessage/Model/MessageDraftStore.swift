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

/// Keeps the messages that are not sent, on this phone only.
///
/// Each one has a folder of its own, with one file for the text and a copy of each file that is not uploaded yet. The copies come first
/// and the text last, and it goes the other way at the end. So a folder without the text is a save that was never finished.
struct MessageDraftStore {
    static let didChange = Notification.Name("MessageDraftStore.didChange")

    /// The ones that a page has open. They are not in the list, or two pages could write into the same one. For the main thread only.
    private static var openIDs = Set<String>()
    private static let name = "Drafts"
    private static let textName = "draft.json"

    private let place: UnsentWorkFolder

    init(place: UnsentWorkFolder = .shared) {
        self.place = place
    }

    // MARK: - Read

    /// The newest one first.
    func drafts(of session: LoginSession) -> [MessageDraft] {
        allDrafts(of: session).filter { !Self.openIDs.contains($0.id) }
    }

    /// Also those that a page has open, as they were at their last save.
    func allDrafts(of session: LoginSession) -> [MessageDraft] {
        folders(in: folder(of: session))
            .compactMap { read(MessageDraft.self, in: $0) }
            .filter { $0.owner.belongs(to: session) }
            .sorted { $0.changedAt > $1.changedAt }
    }

    /// The one that answers the same message in the same way.
    func draft(for options: ComposeMessageOptions, of session: LoginSession) -> MessageDraft? {
        let kind: MessageDraft.Kind
        let conversationID: String
        let messageID: String?
        switch options.messageType {
        case .reply(let conversation, let message), .replyAll(let conversation, let message):
            kind = MessageDraft.Kind(options.messageType)
            conversationID = conversation.id
            messageID = message?.id
        case .new, .forward:
            return nil
        }
        return drafts(of: session).first {
            $0.hasOnlyLeftOutFiles != true && $0.kind == kind && $0.conversationID == conversationID && $0.messageID == messageID
        }
    }

    /// The text that the field of a conversation opens with. An older one stays in the list of messages.
    func lastDraft(inConversation id: String, of session: LoginSession) -> MessageDraft? {
        drafts(of: session).first {
            $0.conversationID == id && [.reply, .replyAll].contains($0.kind) && $0.state == .draft && $0.hasOnlyLeftOutFiles != true
        }
    }

    /// The first message to this guardian in this class that has not arrived for sure, whatever its state is.
    ///
    /// The locked receiver and the subject are the signs of a page that `GuardianTalkAssembly` has made.
    func firstMessage(to guardian: GuardianOfPupil, of session: LoginSession) -> MessageDraft? {
        drafts(of: session).first {
            $0.kind == .new && $0.hasOnlyLeftOutFiles != true && $0.disabledFields.recipientsDisabled && $0.disabledFields.subjectDisabled
                && $0.content.recipients.flatMap(\.ids) == [guardian.id] && $0.content.context == guardian.course
        }
    }

    /// It makes no folder, so it also works on a full phone.
    func url(ofCopy copy: String, in id: String, of session: LoginSession) -> URL {
        folder(of: id, of: session).appendingPathComponent(copy, isDirectory: false)
    }

    // MARK: - Write

    /// - returns: The place of the copy, for `MessageDraft.Attachment.copy`.
    func addCopy(of url: URL, to id: String, of session: LoginSession) throws -> String {
        // An upload has the name of its file, so the name must stay as it is.
        let copy = "\(UUID.string)/\(url.lastPathComponent)"
        try preparePlace(of: session)
        try url.copy(to: self.url(ofCopy: copy, in: id, of: session))
        return copy
    }

    func save(_ draft: MessageDraft, of session: LoginSession) throws {
        try preparePlace(of: session)
        let folder = folder(of: draft.id, of: session)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(draft).write(to: folder.appendingPathComponent(Self.textName), options: .atomic)

        let used = draft.attachments.compactMap { $0.copy?.split(separator: "/").first.map(String.init) }
        for copy in folders(in: folder) where !used.contains(copy.lastPathComponent) {
            try? FileManager.default.removeItem(at: copy)
        }
        changed()
    }

    /// Only for what the app has learned about the attempts. The page that has the draft open can have files that are not in its text yet, so
    /// this takes no copy away.
    func updateAttempts(of draft: MessageDraft, of session: LoginSession) throws {
        let folder = folder(of: draft.id, of: session)
        guard hasText(folder) else { return }
        try JSONEncoder().encode(draft).write(to: folder.appendingPathComponent(Self.textName), options: .atomic)
        changed()
    }

    func remove(_ id: String, of session: LoginSession) {
        remove(folder(of: id, of: session))
        changed()
    }

    func setOpen(_ isOpen: Bool, _ id: String) {
        if isOpen {
            Self.openIDs.insert(id)
        } else {
            Self.openIDs.remove(id)
        }
        changed()
    }

    /// Before the first unlock of the phone the text cannot be read, but the app sees that it is there. So this deletes no real draft.
    func removeUnfinished(of session: LoginSession) {
        for folder in folders(in: folder(of: session))
        where !hasText(folder) && !Self.openIDs.contains(folder.lastPathComponent) {
            remove(folder)
        }
    }

    // MARK: - Private helpers

    private func changed() {
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    private func remove(_ folder: URL) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(Self.textName))
        try? FileManager.default.removeItem(at: folder)
    }

    /// Only this place has the protection of the phone and is not in the backup. So it comes before the first file.
    private func preparePlace(of session: LoginSession) throws {
        _ = try place.folder(named: Self.name, of: session)
    }

    private func folder(of session: LoginSession) -> URL {
        place.root
            .appendingPathComponent(Self.name, isDirectory: true)
            .appendingPathComponent(session.uniqueID, isDirectory: true)
    }

    private func folder(of id: String, of session: LoginSession) -> URL {
        folder(of: session).appendingPathComponent(id, isDirectory: true)
    }

    private func hasText(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(Self.textName).path)
    }

    private func read<T: Decodable>(_ type: T.Type, in folder: URL) -> T? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(Self.textName)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func folders(in url: URL) -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return all.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
    }
}

// MARK: - Logout

extension MessageDraftStore: UnsentWorkKeeper {

    /// Also a draft that a later version of the app has written another way still says whose it is.
    private struct Sender: Decodable {
        let owner: MessageDraft.Owner
    }

    func hasUnsentWork(of session: LoginSession) -> Bool {
        allFolders(of: session).contains(where: hasText)
    }

    func removeUnsentWork(of session: LoginSession) {
        allFolders(of: session).forEach(remove)
        changed()
    }

    private func allFolders(of session: LoginSession) -> [URL] {
        folders(in: place.root.appendingPathComponent(Self.name)).flatMap { account in
            let isOwn = account.lastPathComponent == session.uniqueID
            return folders(in: account).filter { isOwn || read(Sender.self, in: $0)?.owner.belongs(to: session) == true }
        }
    }
}
