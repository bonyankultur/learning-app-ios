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
import CombineSchedulers
import UIKit

/// The field at the bottom of a conversation.
///
/// Each message has a `ComposeMessageViewModel` of its own, as on a page. So its draft, its files and the rules against sending two times stay
/// as they are, and an answer that is still on its way does not hold up the next one.
final class TalkFieldViewModel: ObservableObject {

    enum OpenedNames: String, Identifiable {
        case toRead
        /// The line has only numbers, so the names come before the message goes out.
        case toSend
        var id: String { rawValue }
    }

    /// What the person has begun to write before this conversation was there.
    struct EarlierText {
        let text: String
        /// The field has it, and it is on the phone as a draft of this conversation.
        let didMove: () -> Void
    }

    /// How the page of a new conversation comes to its end.
    enum NewTalkEnd: Equatable {
        /// The ID is nil if the app has only learned later that the message is there.
        case sent(conversationID: String?)
        /// The person has gone back. What they have written waits as a draft.
        case closed
    }

    // MARK: - Outputs

    /// Nil until the conversation is there.
    @Published private(set) var compose: ComposeMessageViewModel?
    @Published private(set) var hasContent = false
    /// A message has left the field since the page has opened.
    @Published private(set) var hasSent = false
    /// Set while the message still stands in the field and goes out, for example because the server looks for its file first. The list is the
    /// one of the next message already, but the page must show who gets this one.
    @Published private(set) var pressedLine: TalkLine?
    /// The list of all people of the conversation.
    @Published var openedNames: OpenedNames?
    let receivers: TalkReceivers
    /// It comes into the field when the conversation opens, if there is no newer draft in it.
    var earlierText: EarlierText?

    // MARK: - Private

    private let lastDraft: (_ conversationID: String) -> MessageDraft?
    private let makeCompose: (ComposeMessageOptions) -> ComposeMessageViewModel
    private let didSend: () -> Void
    private var conversation: Conversation?
    private var newTalkDidEnd: ((NewTalkEnd) -> Void)?
    /// The message is on its way out of the field.
    private var pressed: [TalkReceivers.Person]?
    private var isClosed = false
    private var lastLeftAt: Date?
    private static let waitBeforeRecording: TimeInterval = 0.5
    private var composeSubscriptions = Set<AnyCancellable>()
    private var subscriptions = Set<AnyCancellable>()

    /// - parameters:
    ///   - lastDraft: The text that the person has left in this conversation.
    ///   - didSend: The server has the message, and no row waits for it.
    init(
        receivers: TalkReceivers,
        lastDraft: @escaping (_ conversationID: String) -> MessageDraft?,
        makeCompose: @escaping (ComposeMessageOptions) -> ComposeMessageViewModel,
        didSend: @escaping () -> Void
    ) {
        self.receivers = receivers
        self.lastDraft = lastDraft
        self.makeCompose = makeCompose
        self.didSend = didSend

        NotificationCenter.default
            .publisher(for: UnsentPages.willCloseForAnotherUser)
            .sink { [weak self] _ in self?.close() }
            .store(in: &subscriptions)
        // On a full phone the way back must ask from the first letter on. The next save would come a second later.
        $hasContent
            .filter { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, !isClosed else { return }
                _ = compose?.isSavedAsDraft
            }
            .store(in: &subscriptions)
    }

    // MARK: - Inputs

    /// For each answer of the server. Only the first one opens the field.
    func open(in conversation: Conversation) {
        self.conversation = conversation
        guard compose == nil, !isClosed else { return }
        let draft = lastDraft(conversation.id)
        if let draft { receivers.openDraft(receiverIDs: draft.content.recipients.flatMap(\.ids)) }
        start(ComposeMessageOptions(inTalk: conversation, draft: draft))
        if draft == nil { takeEarlierText() }
    }

    private func takeEarlierText() {
        guard let earlierText, let compose, !earlierText.text.trimmed().isEmpty else { return }
        self.earlierText = nil
        compose.bodyText = earlierText.text
        // On a full phone the old draft is the only one.
        if compose.isSavedAsDraft { earlierText.didMove() }
    }

    /// For the first message to one person. Another page follows it.
    func openNewTalk(with person: TalkReceivers.Person, options: ComposeMessageOptions, didEnd: @escaping (NewTalkEnd) -> Void) {
        guard compose == nil, !isClosed else { return }
        newTalkDidEnd = didEnd
        receivers.startNewTalk(with: person)
        start(options)
    }

    /// - parameters:
    ///   - line: The one that stood on the screen with the button.
    func send(_ line: TalkLine, from viewController: WeakViewController) {
        guard let compose, compose.sendButtonActive, !compose.isSending else { return }
        let people = receivers.people
        switch receivers.press(line, draftID: compose.draftID) {
        case .stopped:
            openedNames = nil
            UIAccessibility.announce(TalkLine(of: receivers).spokenText)
        case .readNamesFirst:
            openedNames = .toSend
        case .goesOut(let receiverIDs):
            openedNames = nil
            let receiving = people.filter { receiverIDs.contains($0.id) }
            pressed = receiving
            pressedLine = line
            compose.send(to: receiving.map(Recipient.init(person:)), from: viewController)
            // It can stop before it has begun, for example while the app works for another account.
            if self.compose === compose, !compose.isSending { didStop() }
        }
    }

    /// Whether the list of names is too long for half a page of a phone.
    static func needsFullHeight(receivers: Int, others: Int) -> Bool {
        let titles = receivers > 0 && others > 0 ? 2 : 1
        // Below the names are two rows with "Reply" and "Reply All", or the button to send, which is as high.
        return receivers + others + titles + 2 > 6
    }

    func openNames() {
        // It would show those of the next message.
        if pressedLine == nil { openedNames = .toRead }
    }

    /// The microphone comes to the place of the button to send, so the second tap of two would open the recorder.
    var canRecord: Bool {
        lastLeftAt.map { Clock.now.timeIntervalSince($0) >= Self.waitBeforeRecording } ?? true
    }

    /// False for a small child who is alone in the conversation without a login. Nothing can go out there, so nobody should make a recording.
    var canAddFiles: Bool { receivers.unreached.isEmpty }

    func record(from viewController: WeakViewController) {
        if canRecord, canAddFiles { compose?.recordButtonDidTap(viewController: viewController) }
    }

    /// The page has gone, or another person uses the app. The text stays as a draft.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        openedNames = nil
        composeSubscriptions = []
        compose?.willCloseForAnotherUser()
        receivers.end()
    }

    // MARK: - Private helpers

    private func start(_ options: ComposeMessageOptions) {
        composeSubscriptions = []
        let compose = makeCompose(options)
        compose.didStopInTalk = { [weak self] in self?.didStop() }
        compose.didLeaveTalk = { [weak self] isSent in self?.didLeave(isSent: isSent) }
        self.compose = compose

        // The values come before they are in the model.
        compose.$bodyText.combineLatest(compose.$attachments)
            .map { [weak compose] text, files in compose?.hasContent(text: text, files: files) ?? false }
            .removeDuplicates()
            .sink { [weak self] hasContent in
                self?.hasContent = hasContent
                self?.receivers.didWrite(hasContent: hasContent)
            }
            .store(in: &composeSubscriptions)
        // The draft of the message must have the people of the line.
        receivers.$people
            .sink { [weak compose] people in compose?.setReceivers(people.map(Recipient.init(person:))) }
            .store(in: &composeSubscriptions)
    }

    /// The text is still in the field, so the list must again be the one of this message, and not of the next.
    private func didStop() {
        guard let people = pressed, let compose else { return }
        pressed = nil
        pressedLine = nil
        receivers.didNotGoOut()
        receivers.openDraft(receiverIDs: people.map(\.id))
        compose.setReceivers(receivers.people.map(Recipient.init(person:)))
    }

    private func didLeave(isSent: Bool) {
        pressed = nil
        pressedLine = nil
        lastLeftAt = Clock.now
        hasSent = true
        if let newTalkDidEnd {
            guard !isClosed else { return }
            // The message has left this page, so nothing may save or send it from here once more.
            isClosed = true
            composeSubscriptions = []
            receivers.end()
            return newTalkDidEnd(isSent ? .sent(conversationID: compose?.newConversationID) : .closed)
        }
        guard let conversation, !isClosed else { return }
        start(ComposeMessageOptions(inTalk: conversation))
        if isSent { didSend() }
    }
}

private extension Recipient {

    init(person: TalkReceivers.Person) {
        self.init(id: person.id, name: person.name, avatarURL: nil)
    }
}
