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

/// Writes one message to the phone while its page is open.
final class MessageDraftRecorder {
    let id: String
    let session: LoginSession
    /// As it was when the page opened. Nil for a new message.
    let opened: MessageDraft?

    /// The text is on the phone, but a file is not.
    struct FileNotSaved: Error {}

    private let store: MessageDraftStore
    private(set) var saved: MessageDraft?
    private var copies: [File: String] = [:]
    private var isEnded = false

    init(store: MessageDraftStore, session: LoginSession, opened: MessageDraft?) {
        self.store = store
        self.session = session
        self.opened = opened
        saved = opened
        id = opened?.id ?? UUID.string
        store.setOpen(true, id)
    }

    deinit {
        if !isEnded { store.setOpen(false, id) }
    }

    func save(_ draft: MessageDraft) throws {
        guard !isEnded, !isSaved(draft) else { return }
        try store.save(draft, of: session)
        saved = draft
    }

    /// Nothing is left to save, or the server has the message, or the person does not want it any more.
    func remove() {
        guard !isEnded, saved != nil || !copies.isEmpty else { return }
        store.remove(id, of: session)
        saved = nil
        copies = [:]
    }

    /// After this the page changes nothing more. Its files go away while it closes, and that must not empty the draft.
    func end() {
        isEnded = true
        store.setOpen(false, id)
    }

    // MARK: - Files

    /// The upload has a copy of its own, but the app deletes that one at its next start.
    ///
    /// Only the person takes a file out of a draft. So a file without a copy keeps its place too, and the person sees that it failed.
    /// - returns: Not complete if a copy was not possible, for example on a full phone.
    func attachments(for files: [File], isFromCanvas: (File) -> Bool) -> (attachments: [MessageDraft.Attachment], isComplete: Bool) {
        var isComplete = true
        let attachments = files.map { file in
            do {
                try keepCopy(of: file)
            } catch {
                // If the server has the file already, the message does not need the copy.
                if !file.isUploaded { isComplete = false }
            }
            let isCanvasFile = isFromCanvas(file)
            return MessageDraft.Attachment(
                name: file.shownName,
                size: file.size,
                mimeClass: file.mimeClass,
                contentType: file.contentType,
                copy: copies[file],
                id: file.id,
                url: file.url,
                thumbnailURL: file.thumbnailURL,
                isFromCanvas: isCanvasFile,
                needsCopy: isCanvasFile && !file.isReadyToSend
            )
        }
        return (attachments, isComplete)
    }

    /// The copy of the upload goes away as soon as the server has the file, and Canvas can still leave the file out of the message.
    func keepCopy(of file: File) throws {
        guard copies[file] == nil, let url = file.localFileURL else { return }
        // After the upload only the address is left.
        if file.isUploaded, !FileManager.default.fileExists(atPath: url.path) { return }
        copies[file] = try store.addCopy(of: url, to: id, of: session)
    }

    /// A file of an opened draft has its copy already.
    func keep(_ copy: String, for file: File) {
        copies[file] = copy
    }

    func giveCopy(of file: File, to newFile: File) {
        copies[newFile] = copies.removeValue(forKey: file)
    }

    func url(ofCopy copy: String) -> URL {
        store.url(ofCopy: copy, in: id, of: session)
    }

    func copyURL(of file: File) -> URL? {
        copies[file].flatMap(url(ofCopy:))
    }

    /// The draft knows only its name, for example because the phone was full.
    func isGone(_ file: File) -> Bool {
        guard !file.isUploaded else { return false }
        return ![file.localFileURL, copyURL(of: file)].contains { url in
            url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        }
    }

    private func isSaved(_ draft: MessageDraft) -> Bool {
        guard let saved else { return false }
        return draft.content == saved.content
            && draft.isIndividual == saved.isIndividual
            && draft.removedGuardianIDs ?? [:] == saved.removedGuardianIDs ?? [:]
            && draft.leftPupilIDs ?? [] == saved.leftPupilIDs ?? []
            && draft.isSendFailed == saved.isSendFailed
            && draft.attachments == saved.attachments
            && draft.attempts.count == saved.attempts.count
            && draft.lastSentAt == saved.lastSentAt
            && draft.deliveries == saved.deliveries
            && draft.sentContent == saved.sentContent
            && draft.isKnownMissing == saved.isKnownMissing
    }
}
