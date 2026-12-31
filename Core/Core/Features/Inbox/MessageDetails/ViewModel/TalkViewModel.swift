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
import Foundation

/// One conversation as a talk. `MessageDetailsViewModel` still does all the work with the server; this one puts its messages in order and knows
/// the names.
final class TalkViewModel: ObservableObject {

    // MARK: - Outputs

    @Published private(set) var days: [TalkTimeline.Day] = []
    /// By the ID of the message.
    @Published private(set) var messages: [String: MessageViewModel] = [:]
    let details: MessageDetailsViewModel
    let receivers: TalkReceivers
    let field: TalkFieldViewModel
    /// See `NoticeRefresh.personDidArrive`.
    var didArriveAtNewest: () -> Void = {}
    /// The page is on the screen again, for example after another tab.
    var didAppear: () -> Void = {}
    /// Set if the page lies over the contacts of a pupil. It then has a button of its own to go back there.
    var openedFrom: GuardianTalk?
    /// Until the first message. Not if somebody else has come into the conversation: the line above the field has the names then.
    var contactText: String? { receivers.everybody.count == 1 && !field.hasSent ? openedFrom?.contactText : nil }

    // MARK: - Private

    /// While it is, a message that has gone out needs no line of its own.
    var isOnScreen = false {
        didSet {
            let id = conversation?.id
            if isOnScreen {
                draftWatcher.conversationOnScreen = id
            } else if draftWatcher.conversationOnScreen == id {
                draftWatcher.conversationOnScreen = nil
            }
        }
    }
    private let draftWatcher: MessageDraftWatcher
    private let myID: String
    private let reader: AppEnvironment.App?
    private var conversation: Conversation?
    private var subscriptions = Set<AnyCancellable>()

    init(details: MessageDetailsViewModel, receivers: TalkReceivers, field: TalkFieldViewModel, myID: String, reader: AppEnvironment.App?, draftWatcher: MessageDraftWatcher = .shared) {
        self.details = details
        self.receivers = receivers
        self.field = field
        self.myID = myID
        self.draftWatcher = draftWatcher
        self.reader = reader

        Publishers.CombineLatest3(details.$conversations, details.$messages, details.$answersOnTheirWay)
            .sink { [weak self] in self?.update($0.first, messages: $1, answers: $2) }
            .store(in: &subscriptions)
    }

    deinit {
        field.close()
    }

    private func update(_ conversation: Conversation?, messages: [MessageViewModel], answers: [AnswerOnItsWay]) {
        self.conversation = conversation
        guard let conversation else { return }
        if isOnScreen { draftWatcher.conversationOnScreen = conversation.id }
        receivers.update(conversation, answers: answers)
        if !details.isReadOnly { field.open(in: conversation) }
        self.messages = Dictionary(messages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let new = TalkTimeline(
            messages: messages.compactMap(\.conversationMessage).map {
                .init(id: $0.id, writerID: $0.authorID, date: $0.createdAt, receiverIDs: $0.participantIDs)
            },
            personIDs: Set(receivers.everybody.map(\.id)),
            myID: myID
        )
        if new.days != days { days = new.days }
    }

    // MARK: - Names

    private var names: TalkNames { TalkNames(receivers.everybody) }

    /// False until the conversation is there.
    var hasTitle: Bool { conversation != nil && !title.isEmpty }

    /// The names, or how many families if there are several and Canvas has said it.
    var title: String {
        let others = receivers.everybody
        if let count = familyCount { return String(localized: "\(count) families", bundle: .core) }
        if others.count == 1 { return others[0].name }
        return shortNames.first?.nilIfEmpty ?? details.subject
    }

    /// The names in the title or below it: all of them, and then with one less each time.
    private var shortNames: [String] {
        let others = receivers.everybody
        return TalkNames(others, isForTitle: true).titles(of: others)
    }
    /// What stands there if the names do not fit.
    var shorterTitles: [String] { familyCount == nil && receivers.everybody.count > 1 ? Array(shortNames.dropFirst()) : [] }
    var shorterSubtitles: [String] { familyCount != nil ? Array(shortNames.dropFirst()) : [] }

    /// The class, and for one person also who they are.
    var subtitle: String? {
        let others = receivers.everybody
        if familyCount != nil { return shortNames.first }
        if let openedFrom, others.count == 1 { return GuardianOfPupil.text(ofPupil: openedFrom.guardian.pupilName) }
        let role = others.count == 1 ? others[0].roleText : nil
        return [role, conversation?.contextNameWithClass?.nilIfEmpty].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
    }

    private var familyCount: Int? {
        guard reader == .teacher, case .several(let count) = receivers.familiesOfConversation else { return nil }
        return count
    }

    /// Also for somebody who has left the conversation.
    func name(ofID id: String) -> String {
        names.name(ofID: id) ?? conversation?.participants.first { $0.id == id }?.displayName ?? ""
    }

    /// Below a message that some people of the conversation did not get.
    func onlyToText(_ bubble: TalkTimeline.Bubble) -> String? {
        guard let receiverIDs = bubble.onlyTo else { return nil }
        let me = receiverIDs.contains(myID) ? [String(localized: "you", bundle: .core, comment: "The reader in a list: Only to you and Anna")] : []
        let names = me + receiverIDs.filter { $0 != myID }.map(name(ofID:)).filter { !$0.isEmpty }
        guard !names.isEmpty else { return nil }
        return String(localized: "Only to \(ListFormatter.localizedString(from: names))", bundle: .core)
    }

    // MARK: - Answers on their way

    /// An answer keeps its own people, and the line above the field can have others now.
    func receiverText(of answer: AnswerOnItsWay) -> String? {
        let ids = Set(answer.recipients.flatMap(\.ids))
        guard ids != Set(receivers.people.map(\.id)) else { return nil }
        let people = receivers.everybody.filter { ids.contains($0.id) }
        // Somebody of them has left the conversation, so the draft has the only name.
        let text = people.count == ids.count ? names.text(of: people) : ListFormatter.localizedString(from: answer.recipients.map(\.displayName))
        return String(localized: "To \(text)", bundle: .core, comment: "Names of those who get the message")
    }

    func stateText(of answer: AnswerOnItsWay) -> String {
        switch answer.state {
        case .waiting: String(localized: "Sending", bundle: .core, comment: "A message that is on its way")
        case .maybeSent: String(localized: "Perhaps sent", bundle: .core, comment: "Nobody knows if a message has arrived")
        default: answer.state.title
        }
    }
}

extension TalkReceivers.Person {

    /// Nil if nobody knows it.
    var roleText: String? {
        switch part {
        case .pupil: String(localized: "Pupil", bundle: .core, comment: "The role of a person")
        case .guardian: String(localized: "Guardian", bundle: .core, comment: "The role of a person")
        case .teacher: String(localized: "Teacher", bundle: .core)
        case .unknown: nil
        }
    }
}
