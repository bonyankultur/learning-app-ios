//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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
import CombineExt
import CombineSchedulers
import UIKit

final class ComposeMessageViewModel: ObservableObject {
    // MARK: - Outputs
    @Published public private(set) var recipients: [Recipient] = []
    @Published public var isFilePickerVisible: Bool = false
    @Published public var isImagePickerVisible: Bool = false
    @Published public var isTakePhotoVisible: Bool = false
    @Published public var isAudioRecordVisible: Bool = false
    @Published public private(set) var state: ScreenState = .data {
        didSet {
            guard oldValue == .loading, state == .data else { return }
            didStopInTalk?()
            // A refusal of an earlier send can have come in the meantime.
            if isWaitingForAnswer { DispatchQueue.main.async { [weak self] in self?.lookForRefusal() } }
        }
    }

    @Published public private(set) var isContextDisabled: Bool = false
    @Published public private(set) var isRecipientsDisabled: Bool = false
    @Published public private(set) var isSubjectDisabled: Bool = false
    @Published public private(set) var isMessageDisabled: Bool = false
    @Published public private(set) var isIndividualDisabled: Bool = false
    @Published public private(set) var isSendIndividualToggleDisabled: Bool = false
    @Published public private(set) var isBulkMessagingEnforcedBasedOnStudentAccessRestriction: Bool = false
    @Published public var isShowingErrorDialog = false
    @Published var isShowingSendAgainDialog = false
    @Published var isShowingNoAnswerAlert = false
    /// The server has needed long already. The person can close the page now, and the send goes on.
    @Published private(set) var isSendSlow = false
    var isSending: Bool { state == .loading }
    /// The message can still arrive, so the person can read it and send it again, but not change it.
    @Published private(set) var isWaitingForAnswer: Bool
    /// Nobody knows whether the message is there. The person can only send it again or delete it.
    let isMaybeSent: Bool
    /// The page of such a message has its own button, beside the reason.
    var isSendButtonVisible: Bool { !isMaybeSent || isSending }
    @Published var isShowingDeleteDialog = false
    var isReadOnly: Bool { isSending || isLocked }
    /// It has perhaps arrived, or a part of it has, so nobody can change it.
    private var isLocked: Bool { isWaitingForAnswer || isMaybeSent || isPartlySent || hasOnlyLeftOutFiles }
    /// The person has pressed the button to send these files at their message. So the page sends by itself as soon as they are ready.
    private let hasOnlyLeftOutFiles: Bool
    private var hasPressedSend = false
    /// Set as soon as the message goes to several families.
    @Published private(set) var deliveries: [MessageDelivery]?
    /// Some families have the message, so the others must get the same one.
    var isPartlySent: Bool { deliveries?.contains(where: \.canBeOnServer) == true }
    /// Every family has it, and the page closes. Until it is gone, it looks as if the last one still goes out.
    @Published private(set) var isClosingAfterFamilies = false
    var looksSending: Bool { isSending || isClosingAfterFamilies }
    @Published var isShowingNotAllAlert = false
    private(set) var notAllText = ""
    @Published private(set) var searchedRecipients: [Recipient] = []
    @Published public private(set) var expandedIncludedMessageIds = [String]()

    public let title = String(localized: "[No Subject]", bundle: .core)
    public var sendButtonActive: Bool {
        !recipients.isEmpty
        // After the first send the receivers are fixed.
        && (hasFixedReceivers || families.isReadyToSend || families.hasOnlyEmptyGroups)
        // The files of an opened draft are not all in the list yet, and the message must not go out without them.
        && missingFileCount == 0
        && (hasText || !attachments.isEmpty || isForward)
        && attachments.allSatisfy(\.isReadyToSend)
        && !isStopped
    }
    /// The message to a group can be there already, and the page cannot change it. So it goes to those of that press once more, also if the
    /// group is empty now or is deleted.
    private var firstPress: MessageParameters? {
        guard deliveries == nil, isWaitingForAnswer || isMaybeSent, recipients.contains(where: { $0.groupID != nil }) else { return nil }
        return openAttempts.last?.parameters
    }
    /// What the group is now says nothing about this message.
    var isForFirstPress: Bool { firstPress != nil }
    var hasFixedReceivers: Bool { deliveries != nil || isForFirstPress }

    /// "All Teachers" in a course where the sender is the only one.
    private var hasNobody: Bool {
        !recipients.isEmpty && recipients.allSatisfy { $0.groupID == nil && $0.ids.isEmpty }
    }
    @Published private var didPressWithNobody = false

    /// The button to send stays active then, because only a press says why nothing goes out.
    var nobodyText: String? {
        didPressWithNobody && hasNobody
            ? String(localized: "The message was not sent. There are no other teachers in the course.", bundle: .core)
            : nil
    }

    /// The list of an anonymous task gives no names. Without a word, the empty line looks like a fault.
    var anonymousTaskText: String? {
        isAnonymousTask && recipients.isEmpty
            ? String(localized: "The assignment is anonymous. So no recipients are selected.", bundle: .core)
            : nil
    }

    struct OpenedList: Identifiable, Equatable {
        /// Nil for all receivers of the message.
        let recipient: Recipient?
        var id: String { title }
        var title: String { recipient?.displayName ?? String(localized: "Recipients", bundle: .core) }
    }

    /// The page with the names behind a receiver.
    @Published var openedList: OpenedList?

    /// - parameters:
    ///   - recipient: Nil for all of them.
    /// - returns: Nil if there is nothing to see behind the name.
    func list(of recipient: Recipient?) -> ReceiverList? {
        guard hasFixedReceivers else { return families.list(of: recipient) }
        if let deliveries {
            let targets = deliveries.map(\.target)
            let sentIDs = Set(targets.flatMap(\.receiverIDs))
            return ReceiverList(of: recipient, in: targets, unreached: families.unreached.filter { sentIDs.isDisjoint(with: $0.family.pupil.ids) })
        }
        return openAttempts.last?.target.flatMap { ReceiverList(of: recipient, in: [$0]) }
    }

    /// The second line of the pill. It is empty while the app asks, so that nothing moves when the answer comes.
    func pillDetail(for recipient: Recipient) -> String? {
        guard recipient.isList else { return nil }
        if let list = list(of: recipient) { return list.countText }
        return !hasFixedReceivers && [.loading, .failed].contains(families.state) ? "" : nil
    }

    func openList(of recipient: Recipient?) {
        // After the send the page closes, and a list over it would hold it back.
        guard !looksSending, list(of: recipient) != nil else { return }
        openedList = OpenedList(recipient: recipient)
        // Somebody can have come or gone since.
        if !hasFixedReceivers { families.readAgain() }
    }

    /// The line about those who get nothing. They can be in one group, or behind several receivers.
    func unreachedDidTap() {
        let count = families.unreached.count
        openList(of: recipients.first { $0.isList && list(of: $0)?.unreached.count == count })
    }

    /// The forwarded message is the reason to write, so it needs no text of the person. A reply includes messages too, but it needs one.
    private var isForward: Bool {
        kind == .forward
    }
    /// The app puts the signature into the text by itself. So a text with only the signature is not written yet.
    private var hasText: Bool { isWritten(bodyText) }
    private func isWritten(_ text: String) -> Bool {
        let text = text.trimmed()
        return !text.isEmpty && text != insertedSignature
    }

    // MARK: - Who gets an answer

    /// An answer from this page passes the same stops as one from the field of the talk. Nil for a new message, which has rules of its own, and
    /// in the talk, where the field has asked already.
    private(set) lazy var stops = makeStops()
    /// The names of several families come before the answer goes out.
    @Published var openedNames: TalkFieldViewModel.OpenedNames?
    private var isSendingAfterNames = false
    private var isStoppedAfterNames = false
    /// How many presses a line has stopped. Then the page must show that line.
    @Published private(set) var stopCount = 0

    /// Who gets the answer, and what is in its way.
    var stopLine: TalkLine? {
        guard let stops, conversation != nil, !stops.people.isEmpty || !stops.outsiders.isEmpty else { return nil }
        return TalkLine(of: stops, isLocked: isLocked)
    }

    /// The phone can have the conversation without its people, if the server has left them out of an answer.
    ///
    /// `conversation` itself is no answer: it changes as soon as the database has the people, and that is before `stops` hears of them.
    private var areTalkPeopleKnown: Bool { stops?.everybody.isEmpty == false }

    /// Set if the answer goes to more than one family.
    var reachText: String? { stopLine.flatMap { $0.kind == .several ? $0.text : nil } }

    /// Only small children without a login get it, or somebody is not in the conversation.
    private var isStopped: Bool { stops.map { !$0.unreached.isEmpty || !$0.outsiders.isEmpty } ?? false }

    /// A red line on the page says why the answer does not go out.
    private var isReasonShown: Bool { stopLine?.notes.contains(where: \.isRed) == true }

    /// The answer cannot go out, and nobody can change it. So the text must find its way into a new message.
    var canOnlyCopy: Bool { isLocked && isStopped && hasText }

    /// An answer goes only to people who are in the conversation, as in the field of the talk.
    var canAddRecipients: Bool { isCourseVisible && !isAnswer }

    /// Nobody could come back into an answer. So only those go out who must.
    func canRemove(_ recipient: Recipient) -> Bool {
        isAnswer ? stops?.outsiders.contains(recipient) == true : isCourseVisible
    }

    private func makeStops() -> TalkReceivers? {
        guard isAnswer, !isInTalk else { return nil }
        return TalkReceivers(
            myID: sender?.userID ?? "",
            reader: env.app,
            interactor: familyInteractor,
            isBusy: { [env] in env.root.isBusyForAnotherAccount },
            scheduler: scheduler
        )
    }

    private func bindStops() {
        guard let stops else { return }
        selectedRecipients
            .sink { [stops] in stops.setReceivers($0) }
            .store(in: &subscriptions)
        stops.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &subscriptions)
    }

    /// Each press comes through here before anything goes out. What is not known yet is asked first.
    private func passStops(then send: @escaping () -> Void) {
        let hasOthers = recipients.contains { $0.ids.contains { $0 != sender?.userID } }
        guard let stops, hasOthers else { return send() }
        if stops.question == .failed { stops.askAgain() }
        guard !areTalkPeopleKnown || stops.isAsking else { return pass(stops, then: send) }

        startSending()
        if !areTalkPeopleKnown {
            guard let id = draftRecorder?.opened?.conversationID ?? conversation?.id else { return didFailSendingMessage() }
            loadConversation(id, ignoreCache: true) { [weak self] in
                guard let self, isSending, !areTalkPeopleKnown else { return }
                didFailSendingMessage()
            }
            .store(in: &sending)
        }
        stops.objectWillChange
            .prepend(())
            // The values come after this signal.
            .receive(on: DispatchQueue.main)
            .first { [weak self] in self?.areTalkPeopleKnown == true && !stops.isAsking }
            .sink { [weak self] in
                guard let self, isSending else { return }
                pass(stops, then: send)
            }
            .store(in: &sending)
    }

    private func pass(_ stops: TalkReceivers, then send: () -> Void) {
        let line = TalkLine(of: stops)
        stops.didShow(line)
        switch stops.check(line) {
        case .goesOut:
            send()
        case .readNamesFirst:
            state = .data
            // A question can still be closing, and the page sees only the last value of one turn.
            openedNames = nil
            scheduler.schedule { [weak self] in self?.openedNames = .toSend }
        // Nobody may think that an answer has gone out when it has not.
        case .stopped where stops.question == .failed || !isReasonShown:
            didFailSendingMessage()
        case .stopped:
            state = .data
            stopCount += 1
            UIAccessibility.announce(TalkLine(of: stops, isLocked: isLocked).spokenText)
        }
    }

    /// The button below the names.
    /// - parameters:
    ///   - line: The one with which the button was drawn.
    func namesDidSend(_ line: TalkLine) {
        if case .goesOut = stops?.check(line) {
            isSendingAfterNames = true
        } else {
            stopCount += 1
            isStoppedAfterNames = !isReasonShown
        }
        openedNames = nil
    }

    /// While the list of names is still there, the page could not close after the send. So the message goes out when the list has gone.
    func namesDidClose() {
        if isStoppedAfterNames {
            isStoppedAfterNames = false
            return didFailSendingMessage()
        }
        guard isSendingAfterNames else { return }
        isSendingAfterNames = false
        // Another press can have been faster, for example the button of a question.
        guard !isSending else { return }
        sendOnce(from: viewController)
    }

    // MARK: - In a talk

    var draftID: String? { draftRecorder?.id }
    /// The text is only here, for example on a full phone. The way back must ask then.
    @Published private(set) var isSaveFailing = false

    /// With the values that come next: the page reads them before they are here.
    func hasContent(text: String, files: [File]) -> Bool {
        isWritten(text) || !files.isEmpty || missingFileCount > 0
    }

    /// Set as soon as the server has the first message of a new conversation.
    private(set) var newConversationID: String?

    /// The app has found them, so they are no unsaved change. A new conversation keeps the one receiver with which it was opened.
    func setReceivers(_ receivers: [Recipient]) {
        guard isInTalk, isAnswer, !isReadOnly, receivers != selectedRecipients.value else { return }
        untouched.recipients = receivers
        selectedRecipients.send(receivers)
    }

    /// - parameters:
    ///   - receivers: The answer of `TalkReceivers` to this press.
    func send(to receivers: [Recipient], from viewController: WeakViewController) {
        guard isInTalk, !isReadOnly, !receivers.isEmpty else { return }
        guard isAnswer || Set(receivers.flatMap(\.ids)) == Set(recipients.flatMap(\.ids)) else { return }
        setReceivers(receivers)
        didTapSend.accept(viewController)
    }

    /// The draft is on the phone and waits for the answer. On a full phone it is not, and then the text stays in the field until the answer.
    ///
    /// A new conversation has no place for a bubble yet. So its text stays in the field until the answer.
    private func leaveTalkIfSaved(_ attempt: SendAttempt) {
        guard isInTalk, isAnswer, draftRecorder?.saved?.lastSentAt == attempt.startedAt else { return }
        leaveTheSendToTheWatcher()
        interactor.release()
        didLeaveTalk?(false)
    }

    /// While a question is open, somebody can leave the conversation. The line above the field does not have them any more. On the page of a
    /// letter, the app can have learned that nobody can read the answer.
    private func canStillGoOut(_ parameters: MessageParameters) -> Bool {
        isInTalk ? Set(parameters.recipientIDs).isSubset(of: recipients.flatMap(\.ids)) : !isStopped
    }

    /// The person sees the new line, and the next press goes to those. The question is still closing, so the alert waits for it.
    private func stopInTalk() {
        scheduler.schedule { [weak self] in self?.didFailSendingMessage() }
    }

    private func didSendInTalk() {
        draftRecorder?.remove()
        draftRecorder?.end()
        NotificationCenter.default.post(name: GetUnansweredSentMessages.didSend, object: nil)
        let leftOutCount = draftRecorder.flatMap { draftStore?.leftOutCount(ofDraft: $0.id, of: $0.session) } ?? 0
        if leftOutCount > 0 { viewController.value.snackBarOnScreen().showSent("", leftOutCount: leftOutCount) }
        interactor.release()
        didLeaveTalk?(true)
    }

    // MARK: -

    private(set) var alwaysShowRecipients: Bool = false
    /// The guardians who get a teacher's message too.
    private(set) lazy var families = makeFamilies()

    /// False for an answer in a conversation that belongs to no course. An empty row that is locked says nothing, and without a course
    /// there are no other people to choose.
    var isCourseVisible: Bool {
        selectedContext != nil || !isContextDisabled
    }

    // MARK: - Inputs
    public let didTapSend = PassthroughRelay<WeakViewController>()
    public let didTapCancel = PassthroughRelay<WeakViewController>()
    public let didSelectRecipient = PassthroughRelay<Recipient>()
    public let didRemoveRecipient = PassthroughRelay<Recipient>()
    public var selectedRecipients = CurrentValueSubject<[Recipient], Never>([])
    public var didSelectFile = PassthroughRelay<(WeakViewController, URL?)>()
    public let didRemoveFile = PassthroughRelay<File>()
    public let didTapRetryFile = PassthroughRelay<File>()

    // MARK: - Inputs / Outputs
    @Published var textRecipientSearch = ""
    @Published public var sendIndividual: Bool = false
    @Published public var bodyText: String = ""
    @Published public var subject: String = ""
    @Published public var selectedContext: RecipientContext?
    @Published public var conversation: Conversation?
    @Published public var includedMessages: [ConversationMessage] = []
    @Published public var attachments: [File] = []
    @Published public var isShowingCancelDialog = false
    @Published var showSearchRecipientsView: Bool = false
    @Published var isShowingFileNotSavedAlert = false
    @Published var isShowingFileNotAddedAlert = false
    let fileNotAddedAlert = ErrorAlertViewModel(
        title: String(localized: "The file could not be saved", bundle: .core),
        message: String(localized: "The storage may be full. Your message is still here.", bundle: .core)
    )
    @Published var isShowingNotSavedAlert = false
    /// Only while the message is sent. The page must stay then, because nobody else would know of the message.
    @Published var isShowingSaveErrorAlert = false
    let saveErrorAlert = ErrorAlertViewModel(
        title: String(localized: "The draft could not be saved", bundle: .core),
        message: String(localized: "The storage may be full. Your message is still here.", bundle: .core)
    )

    let errorAlert = ConfirmationAlertViewModel(
        title: String(localized: "The message was not sent", bundle: .core),
        message: ComposeMessageViewModel.textIsKept,
        cancelButtonTitle: String(localized: "Continue Writing", bundle: .core),
        confirmButtonTitle: String(localized: "Retry", bundle: .core),
        isDestructive: false
    )
    private static var textIsKept: String { String(localized: "What you have written is still here.", bundle: .core) }
    let sendAgainAlert = ConfirmationAlertViewModel(
        title: String(localized: "The message may already have been sent.", bundle: .core),
        message: String(localized: "Send it again?", bundle: .core),
        cancelButtonTitle: String(localized: "Cancel", bundle: .core),
        confirmButtonTitle: String(localized: "Send Again", bundle: .core)
    )
    /// In a talk. "Retry" would send to the people of the last press, and the line above the field can have others now.
    @Published var isShowingNotSentAlert = false
    private(set) var notSentAlert = ErrorAlertViewModel()
    @Published var isShowingNotReachedAlert = false
    private(set) var notReachedAlert = ErrorAlertViewModel()
    let env: AppEnvironment

    // MARK: - Private
    /// What the app has filled in by itself.
    private var untouched = MessageDraft.Content()
    public let didTapRetry = PassthroughRelay<WeakViewController>()
    private var viewController = WeakViewController() {
        didSet { if !hasPage { hasPage = true } }
    }
    @Published private var hasPage = false
    /// The last family got the message after the draft was opened, but before its page was there to close.
    private var isSentBeforePage = false
    private var subscriptions = Set<AnyCancellable>()
    private let interactor: ComposeMessageInteractor
    private let recipientInteractor: RecipientInteractor
    private let settingsInteractor: InboxSettingsInteractor
    private let studentAccessInteractor: StudentAccessInteractor
    private let familyInteractor: FamilyInteractor
    private let avPermissionViewModel: AVPermissionViewModel
    private let scheduler: AnySchedulerOf<DispatchQueue>
    private let kind: MessageDraft.Kind
    /// The message that this one answers or forwards.
    private let messageID: String?
    private let isInTalk: Bool
    /// The send has stopped, and the message is still in the field.
    var didStopInTalk: (() -> Void)?
    /// The field is free for the next message.
    /// - parameter isSent: False if the message is on its way. Then its draft waits for the answer.
    var didLeaveTalk: ((_ isSent: Bool) -> Void)?
    private let draftRecorder: MessageDraftRecorder?
    private var isSendFailed = false
    /// The server has said no to an earlier send, while this page had the message open.
    private var wasRefused = false
    /// The person still has to hear it.
    private var isRefusalUntold = false {
        didSet { if !isRefusalUntold { refusalTimer = nil } }
    }
    private var refusalTimer: AnyCancellable?
    /// How many files of an opened draft are not in the list yet.
    private var missingFileCount = 0
    private var lastDraftSaveAt = Clock.now
    /// When the server had all files for sure. Nil for a draft, which can have waited for days.
    private var filesKnownAt: Date?
    private static let filesStayKnownFor: TimeInterval = 600
    /// Two questions can find the same one.
    private var replacedFiles = Set<File>()
    /// The ones in the place of those.
    private var newFiles = Set<File>()
    /// The person has pressed the button to send, and the message did not go out.
    @Published private var isHeldForFiles = false
    private var allRecipients = CurrentValueSubject<[Recipient], Never>([])
    private let groupInteractor: GroupReceiversInteractor
    /// For the search. They cost some requests, so they come only when the teacher searches.
    private let groups = CurrentValueSubject<[Recipient], Never>([])
    private var groupsSubscription: AnyCancellable?
    private var autoTeacherSelect: Bool = false
    private var teachersOfStudentID: String?
    private var autoSelectAllRecipients: Bool = false
    private var teacherOnly: Bool = false
    private var isAnonymousTask = false
    private var sendIndividualToggleLastValue: Bool = false
    private let maxRecipientCount = 100
    private var insertedSignature = ""
    private let playSuccess: () -> Void
    /// What this page has tried to send without a clear answer.
    private var openAttempts: [SendAttempt] = []
    private var lastSentAt: Date?
    private var sendAgainAnswer: AnyCancellable?
    /// All that one send does. It ends with the page, so that no answer comes to a page that is gone.
    private var sending = Set<AnyCancellable>()
    private var slowTimer: AnyCancellable?
    private var runningSend: (answer: Future<URLResponse?, Error>, earlier: MessageDraftWatcher.Earlier)?
    private let timeUntilSlow: TimeInterval
    private var familySender: FamilySender?
    private let draftWatcher: MessageDraftWatcher
    private let sendCenter: FamilySendCenter
    private let draftStore: MessageDraftStore?
    private var sentContent: MessageDraft.Content?
    private var isKnownMissing: Bool?
    /// The page has said already that the message can be there, so the next send needs no second question.
    private var isSendAgainConfirmed = false
    /// What goes out if the person does not want to wait.
    private var waitingMessage: (parameters: MessageParameters, isRest: Bool)?
    /// The app can change to another account while this page is open, for example for a download at night.
    private let sender: LoginSession?
    private var swipeGuard: ComposeMessageSwipeGuard?

    // MARK: Public interface
    public init(
        options: ComposeMessageOptions,
        interactor: ComposeMessageInteractor,
        scheduler: AnySchedulerOf<DispatchQueue> = .main,
        recipientInteractor: RecipientInteractor,
        inboxSettingsInteractor: InboxSettingsInteractor,
        studentAccessInteractor: StudentAccessInteractor,
        env: AppEnvironment,
        draftStore: MessageDraftStore? = nil,
        draftWatcher: MessageDraftWatcher = .shared,
        sendCenter: FamilySendCenter = .shared,
        timeUntilSlow: TimeInterval = 10,
        familyInteractor: FamilyInteractor? = nil,
        groupInteractor: GroupReceiversInteractor? = nil,
        playSuccess: @escaping () -> Void = { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    ) {
        self.interactor = interactor
        self.scheduler = scheduler
        self.isWaitingForAnswer = options.draft?.state == .waiting
        self.isMaybeSent = options.draft?.state == .maybeSent
        self.hasOnlyLeftOutFiles = options.draft?.hasOnlyLeftOutFiles == true
        let kind = options.draft?.kind ?? MessageDraft.Kind(options.messageType)
        self.kind = kind
        self.isInTalk = options.isInTalk
        self.messageID = switch options.messageType {
        case .new: nil
        case .reply(_, let message), .replyAll(_, let message), .forward(_, let message): message?.id
        }
        self.recipientInteractor = recipientInteractor
        self.settingsInteractor = inboxSettingsInteractor
        self.studentAccessInteractor = studentAccessInteractor
        self.familyInteractor = familyInteractor ?? FamilyInteractorLive(env: env)
        self.groupInteractor = groupInteractor ?? GroupReceiversInteractorLive(env: env)
        self.avPermissionViewModel = .init()
        self.env = env
        let sender = env.sessionOfNewPage
        self.sender = sender
        self.draftRecorder = draftStore.flatMap { store in
            sender.map { MessageDraftRecorder(store: store, session: $0, opened: options.draft) }
        }
        self.playSuccess = playSuccess
        self.draftWatcher = draftWatcher
        self.sendCenter = sendCenter
        self.draftStore = draftStore
        self.timeUntilSlow = timeUntilSlow
        setIncludedMessages(messageType: options.messageType)
        setOptionItems(options: options)
        bindStops()
        if let draft = options.draft { restore(draft) }

        setupOutputBindings()
        setupInputBindings()
        bindSearchRecipients()
        bindStudentAccessRestriction()
        families.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &subscriptions)
        bindDraft()
        bindRefusal()
        if options.draft == nil {
            if let familyAnswer = options.familyAnswer { addOwnGuardians(of: familyAnswer) }
            if let conversation { stops?.update(conversation) }
        }

        if let id = options.draft?.id, let familySender = sendCenter.giveBack(id) {
            startSending()
            follow(familySender)
        }
        if hasOnlyLeftOutFiles, openAttempts.isEmpty { sendWhenReady() }
        if options.draft == nil {
            filesKnownAt = Clock.now
        } else if !isReadOnly {
            lookForDeletedFilesOfDraft()
        }
    }

    private func sendWhenReady() {
        $attachments.map { _ in }
            .merge(with: $hasPage.map { _ in })
            // The values come after these signals.
            .receive(on: DispatchQueue.main)
            .filter { [weak self] in self.map { $0.hasPage && !$0.hasPressedSend && $0.sendButtonActive } ?? false }
            .first()
            .sink { [weak self] in
                guard let self else { return }
                didTapSend.accept(viewController)
            }
            .store(in: &subscriptions)
    }

    private func makeFamilies() -> FamilyReceiversViewModel {
        // An answer stays in its conversation. A forwarded message is a new one.
        // The one receiver of a new talk is a guardian, and nobody comes along.
        let hasOnlyItsReceivers = isAnswer || isInTalk
        let app = env.app
        let draft = draftRecorder?.opened
        return FamilyReceiversViewModel(
            interactor: familyInteractor,
            recipients: selectedRecipients.eraseToAnyPublisher(),
            context: $selectedContext.map { $0?.context }.eraseToAnyPublisher(),
            isNeeded: { context in !hasOnlyItsReceivers && GuardianRule.includesGuardians(sender: app, context: context) },
            addedGuardianIDs: draft?.addedGuardianIDs ?? [:],
            draftOfBefore: draft.flatMap { draft in
                guard draft.addedGuardianIDs == nil else { return draft.receiversOfBefore }
                return .init(recipients: draft.content.recipients, removedGuardianIDs: draft.removedGuardianIDs ?? [:])
            },
            scheduler: scheduler
        )
    }

    /// Without an answer they stay out. A person of another family must not get the message.
    private func addOwnGuardians(of answer: FamilyAnswer) {
        guard let pupilID = answer.pupilID, !answer.guardiansToCheck.isEmpty else { return }
        familyInteractor
            .guardianIDs(ofPupils: [pupilID], in: answer.course)
            .replaceError(with: [:])
            .receive(on: scheduler)
            .sink { [weak self] found in
                guard let self, !isReadOnly, let ids = found[pupilID] else { return }
                let guardians = answer.guardiansToCheck
                    .filter { ids.contains($0.id) }
                    .map { Recipient(conversationParticipant: $0) }
                    .filter { !self.selectedRecipients.value.contains($0) }
                guard !guardians.isEmpty else { return }
                // The teacher did not choose them, so they are no unsaved change.
                untouched.recipients += guardians
                selectedRecipients.value += guardians
            }
            .store(in: &subscriptions)
    }

    /// An answer stays in its one conversation, and a group has more than one family.
    private var canChooseGroups: Bool {
        !isAnswer && !teacherOnly && GuardianRule.includesGuardians(sender: env.app, context: selectedContext?.context)
    }

    private func loadGroupsForSearch() {
        guard canChooseGroups, groupsSubscription == nil else { return }
        groupsSubscription = groupInteractor
            .groups(in: selectedContext?.context)
            .sink { [groups] in groups.send($0) }
    }

    private func getRecipients() {
        // Nobody can be chosen there who is not in the conversation.
        guard !isAnswer, !isInTalk else { return }
        groupsSubscription = nil
        groups.send([])
        recipientInteractor
            .getRecipients(by: selectedContext?.context, qualifier: nil, env: env)
            .map { [selectedRecipients] values in
                values.filter { recipient in
                    !selectedRecipients.value.contains(where: { selectedRecipient in recipient == selectedRecipient })
                }
            }
            .sink { [weak self] result in
                guard let self else { return }

                allRecipients.send(result)

                if autoSelectAllRecipients {
                    autoSelectAllRecipients = false
                    untouched.recipients = result
                    selectedRecipients.send(result)
                }
            }
            .store(in: &subscriptions)

        if autoTeacherSelect, let studentID = teachersOfStudentID, let context = selectedContext?.context {
            StudentTeachersInteractor(env: env)
                .teachers(ofStudent: studentID, inCourse: context.id)
                // After a failed request the parent chooses the teacher. All teachers would be a wrong guess.
                .sink(receiveCompletion: { _ in }, receiveValue: { [weak self] result in
                    // The parent did not choose these teachers, so they are no unsaved change.
                    self?.untouched.recipients = result.teachers
                    self?.selectedRecipients.send(result.teachers)
                })
                .store(in: &subscriptions)
        } else if autoTeacherSelect {
            recipientInteractor
                .getRecipients(by: selectedContext?.context, qualifier: .teachers, env: env)
                .sink { [weak self] result in
                    self?.untouched.recipients = result
                    self?.selectedRecipients.send(result)
                }
                .store(in: &subscriptions)
        }
    }

    private func bindSearchRecipients() {
        $textRecipientSearch
            .filter { !$0.isEmpty }
            .sink { [weak self] _ in self?.loadGroupsForSearch() }
            .store(in: &subscriptions)

        let people = allRecipients.combineLatest(groups, selectedRecipients)
            .map { people, groups, selected in groups.filter { !selected.contains($0) } + people }
        Publishers.CombineLatest($textRecipientSearch.removeDuplicates(), people)
            .filter { (text, recipients) in
                text.trimmingCharacters(in: .whitespaces).count >= 3 && !recipients.isEmpty
            }
            .map { (text, recipients) in
                recipients.filter { $0.displayName.lowercased().contains(text.lowercased()) }
            }
            .assign(to: &$searchedRecipients)

        $searchedRecipients
            .map { !$0.isEmpty }
            .assign(to: &$showSearchRecipientsView)

        $textRecipientSearch
            .sink { [weak self] text in
                self?.searchedRecipients = text.count >= 3 ? (self?.searchedRecipients ?? []) : []
            }
            .store(in: &subscriptions)
    }

    /// A swipe closes the page as "Cancel" does: at once if nothing is written, and else after the same question.
    func pageDidAppear(_ viewController: WeakViewController) {
        // The page can go on with a message that was sent from an earlier page. Nobody has pressed a button on this one.
        self.viewController = viewController
        if isSentBeforePage {
            isSentBeforePage = false
            return didSendMessage(viewController: viewController, text: FamilySender.textOfSuccess(deliveries ?? []))
        }

        let page = viewController.value.navigationController ?? viewController.value
        guard page.presentingViewController != nil else { return }
        // The way that opened the page can have forbidden the swipe, and then nobody would ask either.
        page.isModalInPresentation = false
        swipeGuard = ComposeMessageSwipeGuard(
            canClose: { [weak self] in self?.canCloseAtOnce ?? true },
            didClose: { [weak self] in self?.didCloseBySwipe() },
            didTryToClose: { [weak self] in
                // While the message is being sent, the page goes away by itself.
                guard self?.state == .data else { return }
                self?.didTapCancel.accept(viewController)
            }
        )
        page.presentationController?.delegate = swipeGuard
    }

    var canCloseAtOnce: Bool {
        isSending ? canLeaveTheSend : isDraftAsOpened || !didApplyChanges()
    }

    /// Saves the draft now. If that was possible, the page can close without a question, also while the message is on its way.
    var isSavedAsDraft: Bool { !didApplyChanges() || (try? saveDraft()) != nil }

    /// Not on a full phone: without the draft, nobody would know of the message any more.
    private var canLeaveTheSend: Bool { isSendSlow && (try? saveDraft()) != nil }

    // This func to hide the filer list recipients when tap on any place
    func clearSearchedRecipients() {
        searchedRecipients = []
    }

    func courseSelectButtonDidTap(viewController: WeakViewController) {
        env.router.show(
            InboxCoursePickerAssembly
                .makeInboxCoursePickerViewController(env: env, selected: selectedContext) { [weak self] course in
                    self?.courseDidSelect(selectedContext: course, viewController: viewController)
                },
            from: viewController
        )
    }

    func courseDidSelect(selectedContext: RecipientContext?, viewController: WeakViewController) {
        self.selectedContext = selectedContext
        selectedRecipients.value.removeAll()

        if let context = selectedContext?.context, autoTeacherSelect {
            selectedRecipients.send([.init(id: "\(context.canvasContextID)_teachers", name: String(localized: "Teachers", bundle: .core), avatarURL: nil)])
        }
        getRecipients()
        closeCourseSelectorDelayed(viewController)
    }

    func addRecipientButtonDidTap(viewController: WeakViewController) {
        guard canAddRecipients, let context = selectedContext else { return }
        let addressbook = AddressBookAssembly.makeAddressbookRoleViewController(
            recipientContext: context,
            teacherOnly: teacherOnly,
            canChooseGroups: canChooseGroups,
            didSelectRecipient: didSelectRecipient,
            selectedRecipients: selectedRecipients,
            env: env
        )
        env.router.show(addressbook, from: viewController, options: .modal(.automatic, isDismissable: false, embedInNav: true, addDoneButton: false, animated: true))
    }

    func attachmentButtonDidTap(viewController: WeakViewController) {
        showAttachmentTypePicker(viewController: viewController)
    }

    func recordButtonDidTap(viewController: WeakViewController) {
        avPermissionViewModel.performAfterMicrophonePermission(from: viewController) { [weak self] in
            self?.isAudioRecordVisible = true
        }
    }

    func addFiles(urls: [URL]) {
        urls.forEach { url in
            if url.startAccessingSecurityScopedResource() {
                addFile(url: url)
            }
        }
    }

    func addFile(url: URL) {
        isImagePickerVisible = false
        isTakePhotoVisible = false
        isFilePickerVisible = false
        isAudioRecordVisible = false

        let gone = goneFile(named: url.lastPathComponent)
        let file = interactor.addFile(url: url)
        // On a full phone the draft says it at its next save.
        if let file { try? draftRecorder?.keepCopy(of: file) }
        guard file != nil else {
            // The page for the choice must close first, or this does not appear.
            return Just(())
                .delay(for: .seconds(1), scheduler: scheduler)
                .sink { [weak self] in self?.isShowingFileNotAddedAlert = true }
                .store(in: &subscriptions)
        }
        if let gone { interactor.removeFile(file: gone) }
    }

    func addFile(file: File) {
        let gone = goneFile(named: file.shownName)
        interactor.addFile(file: file)
        if let gone { interactor.removeFile(file: gone) }
    }

    func isMessageExpanded(message: ConversationMessage) -> Bool {
        expandedIncludedMessageIds.contains(where: { $0 == message.id })
    }

    func toggleMessageExpand(message: ConversationMessage) {
        if isMessageExpanded(message: message) {
            expandedIncludedMessageIds.removeAll(where: { $0 == message.id })
        } else {
            expandedIncludedMessageIds.append(message.id)
        }
    }

    private func showAttachmentTypePicker(viewController: WeakViewController) {
        let sheet = BottomSheetPickerViewController.create()
        sheet.title = String(localized: "Select Attachment Type", bundle: .core)

        sheet.addAction(
            image: .documentLine,
            title: String(localized: "Upload file", bundle: .core),
            accessibilityIdentifier: nil
        ) { [weak self] in
            self?.isFilePickerVisible = true
        }
        sheet.addAction(
            image: .imageLine,
            title: String(localized: "Upload photo", bundle: .core),
            accessibilityIdentifier: nil
        ) { [weak self] in
            self?.isImagePickerVisible = true
        }
        sheet.addAction(
            image: .cameraLine,
            title: String(localized: "Take photo", bundle: .core),
            accessibilityIdentifier: nil
        ) { [weak self] in
            self?.avPermissionViewModel.performAfterCameraPermission(from: viewController) {
                self?.isTakePhotoVisible = true
            }
        }
        sheet.addAction(
            image: .audioLine,
            title: String(localized: "Record audio", bundle: .core),
            accessibilityIdentifier: nil
        ) { [weak self] in
            self?.recordButtonDidTap(viewController: viewController)
        }
        sheet.addAction(
            image: .folderLine,
            title: String(localized: "Attach from Canvas files", bundle: .core),
            accessibilityIdentifier: nil
        ) { [weak self] in
            guard let self, let top = env.window?.rootViewController?.topMostViewController() else { return }

            let picker = AttachmentPickerAssembly.makeCanvasFilePicker(router: env.router, onSelect: addFile)
            let controller = CoreHostingController(picker, env: env)

            env.router.show(controller, from: top, options: .modal(isDismissable: true, embedInNav: true))
        }

        env.router.show(sheet, from: viewController, options: .modal())
    }

    // MARK: Private helpers

    private func setupOutputBindings() {
        didSelectRecipient
            .sink { [weak self] recipient in
                if self?.selectedRecipients.value.contains(recipient) == true {
                    self?.didRemoveRecipient.accept(recipient)
                } else {
                    self?.selectedRecipients.value.append(recipient)
                    self?.allRecipients.value.removeAll { $0 == recipient }
                }
            }
            .store(in: &subscriptions)

        didRemoveRecipient
            .sink { [weak self] recipient in
                // VoiceOver has its own action for this, which also works on a button that is off.
                guard let self, !isReadOnly else { return }
                // The groups have a list of their own.
                if recipient.groupID == nil { allRecipients.value.append(recipient) }
                selectedRecipients.value.removeAll { $0 == recipient }
                UIAccessibility.announce(String(localized: "Removed successfully", bundle: .core))
            }
            .store(in: &subscriptions)

        selectedRecipients
            .assign(to: &$recipients)
        selectedRecipients
            .sink { [weak self] _ in self?.didPressWithNobody = false }
            .store(in: &subscriptions)

        interactor.attachments
            .assign(to: &$attachments)

        $recipients
            .map { [maxRecipientCount] in
                $0.flatMap { $0.ids }.count > maxRecipientCount
            }
            // Without this each new receiver turned off what the person had chosen, and then the receivers saw each other.
            .removeDuplicates()
            .sink { [weak self] isExceedRecipientLimit in
                guard let self else {
                    return
                }
                self.isSendIndividualToggleDisabled = isExceedRecipientLimit
                if isExceedRecipientLimit {
                    self.sendIndividualToggleLastValue = self.sendIndividual
                    self.sendIndividual = true
                } else {
                    self.sendIndividual = sendIndividualToggleLastValue
                }
            }
            .store(in: &subscriptions)

        // A draft has the signature already, and a talk needs none.
        guard draftRecorder?.opened == nil, !isInTalk else { return }

        settingsInteractor.signature
            // If the signature is not returned within 3 seconds, we won't insert it, as per product decision.
            // It might be confusing for users with bad network connection if the body changed while they are already editing.
            .timeout(.seconds(3), scheduler: DispatchQueue.main)
            .sink { [weak self] (useSignature, signature) in
                // During the nightly download the settings are those of the other account.
                if useSignature, let signature, signature.isNotEmpty, self?.isSenderLoggedIn == true {
                    let text = "\n\n---\n\(signature)"
                    self?.insertedSignature = text.trimmed()
                    self?.untouched.text.append(text)
                    self?.bodyText.append(text)
                }
            }
            .store(in: &subscriptions)
    }

    private func setOptionItems(options: ComposeMessageOptions) {
        let disabledFields = options.disabledFields
        self.isContextDisabled = disabledFields.contextDisabled
        self.isRecipientsDisabled = disabledFields.recipientsDisabled
        self.isSubjectDisabled = disabledFields.subjectDisabled
        self.isMessageDisabled = disabledFields.messageDisabled
        self.isIndividualDisabled = disabledFields.individualDisabled

        let fieldContents = options.fieldContents
        self.selectedContext = fieldContents.selectedContext

        self.selectedRecipients.value = fieldContents.selectedRecipients
        self.subject = fieldContents.subjectText
        self.bodyText = fieldContents.bodyText
        sendIndividualToggleLastValue = fieldContents.individualSend
        let extras = options.extras
        self.autoTeacherSelect = extras.autoTeacherSelect
        self.teachersOfStudentID = extras.teachersOfStudentID
        self.alwaysShowRecipients = extras.alwaysShowRecipients
        self.teacherOnly = extras.teacherOnly
        self.isAnonymousTask = extras.isAnonymousTask
        self.autoSelectAllRecipients = extras.selectAllRecipientsInitially
        // Set initial Message Values so can check if there are any changes or not
        untouched = options.draft?.untouched ?? content

        getRecipients()
    }

    private func setIncludedMessages(messageType: ComposeMessageOptions.MessageType) {
        switch messageType {
        case .new:
            conversation = nil
        case .reply(let conversation, let message):
            self.conversation = conversation
            if let message {
                includedMessages = conversation.messages
                    .filter { $0.createdAt ?? Date() <= message.createdAt ?? Date() || $0.id == message.id }
            } else {
                includedMessages = conversation.messages
            }
        case .replyAll(let conversation, let message):
            self.conversation = conversation
            if let message {
                includedMessages = conversation.messages
                    .filter { $0.createdAt ?? Date() <= message.createdAt ?? Date() || $0.id == message.id }
            } else {
                includedMessages = conversation.messages
            }
        case .forward(let conversation, let message):
            if let message {
                includedMessages = [message]
            } else {
                includedMessages = conversation.messages
            }
            self.conversation = conversation
        }
    }

    private func closeCourseSelectorDelayed(_ viewController: WeakViewController) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if let navController = viewController.value.navigationController {
                navController.popViewController(animated: true)
            }
        }
    }

    /// A conversation can belong to no course. Canvas needs none for an answer, and if it refuses a message, the person hears it.
    private func messageParameters() -> MessageParameters {
        let firstPress = firstPress
        let target = families.targets.count == 1 ? families.targets.first : nil
        // Who was in a group when the teacher chose it must never get the message. `families` has those of now.
        let recipientIDs = Array(Set(firstPress?.recipientIDs ?? target?.receiverIDs ?? recipients.filter { $0.groupID == nil }.flatMap { $0.ids }))

        // Canvas refuses a message without a text, also if it has a file, and spaces are no text for it. The button to send is active
        // without a text only for a forwarded message or if there is a file.
        var body = bodyText
        if !hasText {
            let content = isForward
                ? String(localized: "[Forwarded message]", bundle: .core)
                : String(localized: "[Attached file]", bundle: .core)
            let signature = bodyText.trimmed().nilIfEmpty
            body = [content, signature].compactMap { $0 }.joined(separator: "\n\n")
        }

        if subject.isEmpty {
            subject = title
        }
        /// `bulkMessage` refers to:
        /// 1. Sending a message to a group or individuals.
        /// 2. Setting it to true if you are sending a message to more than 100 recipients.
        let isExceedsRecipientsLimit = recipientIDs.count > maxRecipientCount
        // The guardians and the pupil share one conversation.
        let isIndividual = isExceedsRecipientsLimit || isBulkMessagingEnforcedBasedOnStudentAccessRestriction || sendIndividual
        let bulkMessage = firstPress?.bulkMessage ?? (deliveries == nil && families.targets.isEmpty && isIndividual)

        return MessageParameters(
            subject: subject,
            body: body,
            recipientIDs: recipientIDs,
            attachmentIDs: attachments.compactMap { $0.id },
            context: firstPress?.context ?? target?.course ?? selectedContext?.context,
            conversationID: draftRecorder?.opened?.conversationID ?? conversation?.id,
            bulkMessage: bulkMessage,
            includedMessages: includedMessageIDs(for: recipientIDs)
        )
    }

    /// Canvas gives older messages to the receivers who do not have them. In an answer, somebody of the conversation without a copy was left out
    /// by the writer of that message, and it must stay so.
    private func includedMessageIDs(for recipientIDs: [String]) -> [String] {
        let ids = draftRecorder?.opened?.includedMessageIDs ?? includedMessages.map { $0.id }
        guard isAnswer else { return ids }
        guard let conversation else { return [] }
        let receivers = Set(recipientIDs).intersection(conversation.audienceIDs)
        let known = Set(conversation.messages.filter { receivers.isSubset(of: $0.participantIDs) }.map(\.id))
        return ids.filter { known.contains($0) }
    }

    private func setupInputBindings() {
        didTapCancel
            .sink { [weak self] viewController in self?.closeOrAsk(viewController) }
            .store(in: &subscriptions)

        didTapSend
            .sink { [weak self] viewController in self?.sendOnce(from: viewController) }
            .store(in: &subscriptions)
        didSelectFile.sink(receiveCompletion: { _ in }, receiveValue: { [weak self] (controller, url) in
            guard let url, let self else { return }
            self.env.router.route(
                to: url.appendingQueryItems(.init(name: "canEdit", value: "false")),
                from: controller,
                options: .modal(isDismissable: true, embedInNav: true, addDoneButton: true)
            )
        })
        .store(in: &subscriptions)

        didRemoveFile
            .sink { [weak self] file in
                guard let self, !isReadOnly else { return }
                interactor.removeFile(file: file)
            }
            .store(in: &subscriptions)

        didTapRetryFile
            .sink { [weak self] file in
                self?.interactor.retry(file: file, copy: self?.draftRecorder?.copyURL(of: file))
            }
            .store(in: &subscriptions)

        didTapRetry
            .handleEvents(receiveOutput: { [weak self] _ in
                guard let self else { return }
                guard isShowingErrorDialog else { return isShowingErrorDialog = true }
                // "Retry" has failed at once, and the message is still closing. It would close again without a word.
                isShowingErrorDialog = false
                scheduler.schedule { [weak self] in self?.isShowingErrorDialog = true }
            })
            .map { [errorAlert] value in
                errorAlert.userConfirmation().map { value }
            }
            .switchToLatest()
            .sink { [weak self] viewController in
                self?.didTapSend.accept(viewController)
            }
            .store(in: &subscriptions)
    }

    private func bindStudentAccessRestriction() {
        studentAccessInteractor
            .isRestricted()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isRestricted in
                // Enforcing bulk messaging only for Teacher app, because we want to NOT enforce it for Student/Parent apps at the moment.
                // We assume restricted Students won't even be able to message other Students.
                self?.isBulkMessagingEnforcedBasedOnStudentAccessRestriction = isRestricted && self?.env.app == .teacher
            }
            .store(in: &subscriptions)
    }

    // MARK: Send

    private var isAnswer: Bool {
        switch kind {
        case .reply, .replyAll: true
        // In the old conversation Canvas gives a forwarded message to nobody, or it lets the new person into the conversation.
        case .new, .forward: false
        }
    }

    /// Canvas would take the same message a second time. So after an attempt without a clear answer the app first asks what is there.
    private func sendOnce(from viewController: WeakViewController) {
        self.viewController = viewController
        hasPressedSend = true
        if hasNobody {
            didPressWithNobody = true
            if let nobodyText { UIAccessibility.announce(nobodyText) }
            return
        }
        passStops { [weak self] in self?.sendToKnownReceivers() }
    }

    private func sendToKnownReceivers() {
        // An older question can still be open while the receivers change. Without the guardians the message would go to the pupils alone.
        // After a question that has failed, "Retry" in the message about it comes here too, and asks once more.
        let mustAskAgain = families.state == .failed
        guard hasFixedReceivers || families.isReadyToSend || families.hasOnlyEmptyGroups || mustAskAgain else { return didFailSendingMessage() }
        let shown = families.shown
        guard !hasFixedReceivers, families.hasGroups || mustAskAgain else {
            if !hasFixedReceivers, let text = families.textBeforeSend(after: shown) { return UIAccessibility.announce(text) }
            startSending()
            return sendWithKnownFiles()
        }
        startSending()
        families.readAgain { [weak self] in
            guard let self, isSending else { return }
            // The text stays, and the line under the receivers says why.
            if families.isReadyToSend {
                // For example, a pupil has come into the group. The teacher sees it, and the next press sends.
                guard let text = families.textBeforeSend(after: shown) else { return sendWithKnownFiles() }
                state = .data
                return UIAccessibility.announce(text)
            }
            guard families.hasOnlyEmptyGroups else { return didFailSendingMessage() }
            state = .data
            families.didNotSendToEmptyGroup(canHaveArrived: !openAttempts.isEmpty)
        }
        // It ends with the page, as the question about the files does.
        .store(in: &sending)
    }

    private func sendWithKnownFiles() {
        let areFilesKnown = filesKnownAt.map { (0..<Self.filesStayKnownFor).contains(Clock.now.timeIntervalSince($0)) } ?? false
        if attachments.isEmpty || areFilesKnown { return sendNow() }
        lookForDeletedFiles { [weak self] areAllThere in
            guard let self, isSending else { return }
            // The row of the file shows its new upload, or that it is gone. The person sends when it is ready.
            if areAllThere, sendButtonActive { return sendNow() }
            isHeldForFiles = true
            state = .data
        }
        // It ends with the page. A message that goes out after that would not be in the draft, and the person could send it a second time.
        .store(in: &sending)
    }

    private func sendNow() {
        let parameters = messageParameters()
        isHeldForFiles = false
        startSending()
        countFilesOfAnswer()
        if deliveries != nil || firstPress == nil && families.targets.count > 1 {
            if deliveries == nil, !openAttempts.isEmpty {
                lookBeforeFamilies(parameters)
            } else {
                sendToFamilies(parameters)
            }
        } else if openAttempts.isEmpty {
            send(parameters)
        } else {
            look(for: parameters)
        }
    }

    /// For the person who has pressed the button and still sees the page. If an upload has failed, the row of the file says what to do.
    var heldText: String? {
        let files = attachments.filter(newFiles.contains)
        guard isHeldForFiles, !isSending, !files.isEmpty, files.allSatisfy({ $0.uploadError == nil }) else { return nil }
        let isOne = files.count == 1
        if files.allSatisfy(\.isReadyToSend) {
            return isOne
                ? String(localized: "The file is ready. Tap Send.", bundle: .core)
                : String(localized: "The files are ready. Tap Send.", bundle: .core)
        }
        return isOne
            ? String(localized: "Not sent yet. One file is being uploaded again. Tap Send when it is ready.", bundle: .core)
            : String(localized: "Not sent yet. \(files.count) files are being uploaded again. Tap Send when they are ready.", bundle: .core)
    }

    private func lookForDeletedFilesOfDraft() {
        $attachments
            // The values come after this signal.
            .receive(on: DispatchQueue.main)
            .filter { [weak self] in !$0.isEmpty && self?.missingFileCount == 0 }
            .first()
            .sink { [weak self] _ in
                guard let self, !isReadOnly else { return }
                lookForDeletedFiles { _ in }.store(in: &subscriptions)
            }
            .store(in: &subscriptions)
    }

    private func lookForDeletedFiles(then next: @escaping (_ areAllThere: Bool) -> Void) -> AnyCancellable {
        interactor
            .deletedFiles(among: attachments.filter(\.isReadyToSend))
            .receive(on: scheduler)
            .sink { [weak self] deleted in
                guard let self else { return }
                if deleted.isComplete { filesKnownAt = Clock.now }
                // The person can have taken one away in the meantime.
                for file in deleted.files where attachments.contains(file) && replacedFiles.insert(file).inserted {
                    guard let newFile = interactor.replaceDeleted(file: file, copy: draftRecorder?.copyURL(of: file)) else { continue }
                    newFiles.insert(newFile)
                    draftRecorder?.giveCopy(of: file, to: newFile)
                }
                next(deleted.files.isEmpty)
            }
    }

    /// The answer can come after the page has closed, so nothing here may need the page.
    private func countFilesOfAnswer() {
        guard let draftRecorder, let sender, !attachments.isEmpty else { return interactor.didAnswer = nil }
        let files = LeftOutFiles(
            draftID: draftRecorder.id,
            attachments: draftRecorder.attachments(for: attachments, isFromCanvas: interactor.isFromCanvas).attachments,
            owner: sender,
            store: draftStore ?? MessageDraftStore()
        )
        interactor.didAnswer = { [env] conversation, parameters in
            // After a logout, nothing of this person may stay on the phone.
            guard sender == env.root.sessionOnScreen || LoginSession.sessions.contains(sender) else { return }
            files.keep(after: conversation, to: parameters)
        }
    }

    /// The answer of the server has only the new message, so its ID belongs to this attempt for sure.
    private func tellWatcherWhenItArrives() {
        guard let attempt = openAttempts.last, let sender else { return }
        let next = interactor.didAnswer
        interactor.didAnswer = { [draftWatcher] conversation, parameters in
            next?(conversation, parameters)
            guard let message = conversation.messages?.first(where: { $0.author_id.value == sender.userID }) else { return }
            draftWatcher.didArrive([message.id.value], of: attempt, owner: sender)
        }
    }

    /// With some settings of the school, Canvas can say "created" with an empty list. Then nobody knows if the message is there, and that must
    /// also be true for the list of messages, which goes on after the page.
    private func createTalk(_ parameters: MessageParameters) -> Future<URLResponse?, Error> {
        var isThere = false
        let next = interactor.didAnswer
        interactor.didAnswer = { [weak self] conversation, parameters in
            next?(conversation, parameters)
            isThere = true
            self?.newConversationID = conversation.id.value
        }
        let answer = interactor.createConversation(parameters: parameters)
        return Future { promise in
            var waiting: AnyCancellable?
            waiting = answer.sink(
                receiveCompletion: { completion in
                    if case .failure(let error) = completion { promise(.failure(error)) }
                    if waiting != nil { waiting = nil }
                },
                receiveValue: { promise(isThere ? .success($0) : .failure(URLError(.badServerResponse))) }
            )
        }
    }

    /// - returns: Nil if the draft is not on the phone. Then the field waits for the answer, and there is no second message.
    private func answerInTurn(_ parameters: MessageParameters, _ attempt: SendAttempt) -> Future<URLResponse?, Error>? {
        guard isInTalk, let sender, let conversationID = parameters.conversationID,
              let draft = draftRecorder?.saved, draft.lastSentAt == attempt.startedAt
        else { return nil }
        return draftWatcher.sendInTurn(draft, in: conversationID, owner: sender) { [interactor, env] in
            // The app can work for another account by now.
            guard sender == env.currentSession else { return Future { $0(.failure(URLError(.cannotConnectToHost))) } }
            return interactor.addConversationMessage(parameters: parameters)
        }
    }

    // MARK: Several families

    /// The page has a title only while it sends.
    var barTitle: String? {
        guard looksSending else { return nil }
        guard let progress = sendProgress else { return String(localized: "Sending…", bundle: .core) }
        return String(localized: "Sending \(progress.number) of \(progress.count)…", bundle: .core)
    }

    /// It stands under the title, so that nothing on the page moves. With many families the title counts, and that says more.
    var barSubtitle: String? {
        guard isSending, isSendSlow, sendProgress == nil else { return nil }
        return String(localized: "This is taking longer than usual.", bundle: .core)
    }

    /// For the title: which one goes out now, and of how many.
    var sendProgress: (number: Int, count: Int)? {
        guard familySender != nil || isClosingAfterFamilies, let deliveries, deliveries.count > 1 else { return nil }
        return deliveries.progress
    }

    /// For the page of a draft that has gone out to a part of the families.
    var partlySentText: String? {
        guard !looksSending, isPartlySent, let deliveries else { return nil }
        let count = deliveries.filter { $0.state == .sent }.count
        return String(localized: "Sent to \(count) of \(deliveries.count)", bundle: .core, comment: "How many of the receivers have got a message")
    }

    /// False if the only ones that are not free are those without an answer. Then nobody knows that they have it.
    var hasSomebodyGotIt: Bool { deliveries?.contains { $0.state == .sent } == true }

    /// One family can have got the message before the teacher added the others. This one would get it a second time.
    private func lookBeforeFamilies(_ parameters: MessageParameters) {
        guard isSenderLoggedIn else { return didFailSendingMessage() }
        let canStillArrive = lastSentAt.map { (0..<MessageDraft.waitingTime).contains(Clock.now.timeIntervalSince($0)) } ?? false

        interactor
            .outcomes(of: openAttempts)
            .replaceError(with: [.unclear])
            .receive(on: scheduler)
            .sink { [weak self] outcomes in
                guard let self else { return }
                // This page cannot be changed, so the last attempt has its text and all its receivers.
                if isSendAgainConfirmed, outcomes.last == .sent { return didSendMessage(viewController: viewController) }
                if !canStillArrive, outcomes.allSatisfy({ $0 == .notSent }) {
                    sendToFamilies(parameters)
                } else {
                    askToSendAgain(parameters, isToFamilies: true)
                }
            }
            .store(in: &sending)
    }

    private func sendToFamilies(_ parameters: MessageParameters, isAnyway: Bool = false) {
        guard isSenderLoggedIn else { return didFailSendingMessage() }
        isSendFailed = true
        // The last open attempt went to other receivers, also if the content is the same. If that one has arrived, it must not stand for
        // this message.
        sentContent = nil
        let deliveries = deliveries ?? families.targets.map { MessageDelivery(target: $0) }
        let familySender = FamilySender(
            deliveries: deliveries,
            parameters: parameters,
            scheduler: scheduler,
            send: { [interactor] in interactor.createConversation(parameters: $0) },
            ask: { [interactor] in interactor.outcomes(of: $0) },
            isAllowed: { [env, sender] in sender == env.currentSession }
        )
        follow(familySender)
        familySender.start(isAnyway: isAnyway)
    }

    private func follow(_ familySender: FamilySender) {
        self.familySender = familySender
        deliveries = familySender.deliveries
        familySender.report(
            didChange: { [weak self] deliveries in
                self?.deliveries = deliveries
                // On a full phone this fails, and the message must go out all the same.
                try? self?.saveDraft()
            },
            didEnd: { [weak self] outcome in self?.didSendToFamilies(outcome) }
        )
    }

    private func didSendToFamilies(_ outcome: FamilySender.Outcome) {
        familySender = nil
        if case .all = outcome {
            guard hasPage else {
                draftRecorder?.remove()
                return isSentBeforePage = true
            }
            return didSendMessage(viewController: viewController, text: FamilySender.textOfSuccess(deliveries ?? []))
        }
        // Nobody has got it, so the teacher can still change everything.
        if !isPartlySent { deliveries = nil }
        try? saveDraft()
        state = .data

        switch outcome {
        case .onlyOpenOnes:
            isShowingNoAnswerAlert = false
            scheduler.schedule { [weak self] in self?.isShowingNoAnswerAlert = true }
        case .notAll(let names):
            SchoolTelemetry.seen(.alert)
            notAllText = String(localized: "It was not possible to send it to \(PeopleNames.text(names).withoutFullStop).", bundle: .core)
            isShowingNotAllAlert = true
        case .all:
            break
        }
    }

    private func startSending() {
        state = .loading
        // The person goes on by themselves, and this send has a result of its own.
        isRefusalUntold = false
        openedList = nil
        openedNames = nil
        sending = []
        isSendSlow = false
        slowTimer = Just(())
            .delay(for: .seconds(timeUntilSlow), scheduler: DispatchQueue.main)
            .sink { [weak self] in
                guard let self, isSending else { return }
                isSendSlow = true
            }
    }

    /// The draft is on the phone with its open attempt, and the row in the list waits for the answer from now on.
    private func leaveTheSendToTheWatcher() {
        sending = []
        slowTimer = nil
        draftRecorder?.end()
        if let runningSend, let draft = draftRecorder?.saved, let sender {
            draftWatcher.follow(runningSend.answer, of: draft, earlier: runningSend.earlier, owner: sender)
        }
        if let familySender, let draft = draftRecorder?.saved, let sender {
            sendCenter.take(familySender, of: draft, owner: sender, store: draftStore ?? MessageDraftStore(), env: env)
        }
        familySender = nil
        runningSend = nil
    }

    /// - parameters:
    ///   - isAfterSend: The app asks by itself, because the send has just ended without an answer.
    ///   - refused: What was known before a send that the server does not work on any more. If the message is not there, it was refused.
    private func look(
        for parameters: MessageParameters,
        isAfterSend: Bool = false,
        refused: MessageDraftWatcher.Earlier? = nil,
        isSecondLook: Bool = false
    ) {
        guard isSenderLoggedIn else { return didFailSendingMessage() }

        let attempts = openAttempts
        interactor
            .outcomes(of: sender.map { draftWatcher.question(about: attempts, of: draftID, owner: $0) } ?? attempts)
            .map { Result<[SendAttempt.Outcome], Error>.success($0) }
            .catch { Just(.failure($0)) }
            .receive(on: scheduler)
            .sink { [weak self] result in
                guard let self else { return }
                switch result {
                case .success(let outcomes) where outcomes.count == attempts.count:
                    if let refused, outcomes.last == .notSent {
                        (openAttempts, sentContent, lastSentAt, isKnownMissing) = refused
                        try? saveDraft()
                        return didFailSendingMessage()
                    }
                    sendAgain(parameters, after: zip(attempts, outcomes).map { ($0, $1) }, isSecondLook: isSecondLook)
                case .failure(let error) where !isAfterSend && SendAttempt.neverLeft(error, seconds: 0):
                    // Without a network nothing can be sent either.
                    didFailSendingMessage()
                default:
                    if canStillArrive(parameters) {
                        askToWait(parameters)
                    } else {
                        askToSendAgain(parameters)
                    }
                }
            }
            .store(in: &sending)
    }

    private func sendAgain(
        _ parameters: MessageParameters,
        after attempts: [(attempt: SendAttempt, outcome: SendAttempt.Outcome)],
        isSecondLook: Bool
    ) {
        // This page cannot be changed, so the last attempt has its text. The questions below would send it now without asking.
        if isSendAgainConfirmed, attempts.last?.outcome == .sent { return didSendMessage(viewController: viewController) }

        let others = attempts.filter { !$0.attempt.isSame(as: parameters, isAnswer: isAnswer) }
        if others.contains(where: { $0.outcome != .notSent }) {
            // The person has changed the message since then, and the older one has arrived.
            return askToSendAgain(parameters)
        }
        guard let same = attempts.first(where: { $0.attempt.isSame(as: parameters, isAnswer: isAnswer) }) else {
            // This text was never sent, so it cannot come two times. But the older one can be on its way.
            let isServerDone = lastSentAt.map { Clock.now.timeIntervalSince($0) > 120 } ?? true
            if isServerDone || isSecondLook { return send(parameters) }
            return others.contains { $0.attempt.parameters.bulkMessage } ? askToSendAgain(parameters) : lookAgainLater(for: parameters)
        }
        let canWait = canStillArrive(parameters)
        switch same.outcome {
        case .sent: didSendMessage(viewController: viewController)
        case .unclear: askToSendAgain(parameters)
        case .notSent where canWait: askToWait(parameters)
        case .notSent: send(parameters)
        // The server can still be at work on the others.
        case .missing(let recipientIDs) where canWait: askToWait(parameters.to(recipientIDs), isRest: true)
        case .missing(let recipientIDs): send(parameters.to(recipientIDs), isRest: true)
        }
    }

    /// The server can still be at work after the phone has lost the connection. No question to it can see that.
    private func canStillArrive(_ parameters: MessageParameters) -> Bool {
        guard let lastSentAt, openAttempts.contains(where: { $0.isSame(as: parameters, isAnswer: isAnswer) }) else { return false }
        return (0..<MessageDraft.waitingTime).contains(Clock.now.timeIntervalSince(lastSentAt))
    }

    private func askToWait(_ parameters: MessageParameters, isRest: Bool = false) {
        state = .data
        // There is nothing to wait for any more.
        if takeRefusal() { return didFailSendingMessage() }
        waitingMessage = (parameters, isRest)
        isShowingNoAnswerAlert = false
        scheduler.schedule { [weak self] in self?.isShowingNoAnswerAlert = true }
    }

    /// The draft waits, and `MessageDraftWatcher` finds out if the message has arrived.
    func waitButtonDidTap(_ viewController: WeakViewController) {
        saveDraftButtonDidTap(viewController)
    }

    func sendAnywayButtonDidTap() {
        if deliveries != nil {
            startSending()
            countFilesOfAnswer()
            return sendToFamilies(messageParameters(), isAnyway: true)
        }
        guard let waitingMessage else { return }
        guard canStillGoOut(waitingMessage.parameters) else { return stopInTalk() }
        startSending()
        countFilesOfAnswer()
        send(waitingMessage.parameters, isRest: waitingMessage.isRest)
    }

    private func lookAgainLater(for parameters: MessageParameters) {
        Just(())
            .delay(for: .seconds(5), scheduler: scheduler)
            .sink { [weak self] in self?.look(for: parameters, isSecondLook: true) }
            .store(in: &sending)
    }

    /// The app still asks the server first. If the message is there, the page closes as after a send.
    func sendAgainButtonDidTap(_ viewController: WeakViewController) {
        guard sendButtonActive else { return }
        isSendAgainConfirmed = true
        sendOnce(from: viewController)
    }

    private func askToSendAgain(_ parameters: MessageParameters, isRest: Bool = false, isToFamilies: Bool = false) {
        if isSendAgainConfirmed { return isToFamilies ? sendToFamilies(parameters) : send(parameters, isRest: isRest) }
        state = .data
        if takeRefusal() { return didFailSendingMessage() }
        // The old question ends here, or one press would send once for each question.
        sendAgainAnswer = sendAgainAlert
            .userConfirmation()
            .sink { [weak self] in
                guard let self else { return }
                guard canStillGoOut(parameters) else { return stopInTalk() }
                startSending()
                if isToFamilies {
                    sendToFamilies(parameters)
                } else {
                    send(parameters, isRest: isRest)
                }
            }
        sendAgainAlert.message = isRest
            ? String(localized: "Send it again to \(names(of: parameters.recipientIDs))?", bundle: .core)
            : String(localized: "Send it again?", bundle: .core)
        isShowingSendAgainDialog = false
        // The page sees only the last value of one turn, and then an open question would stay as it is.
        scheduler.schedule { [weak self] in self?.isShowingSendAgainDialog = true }
    }

    /// - parameters:
    ///   - isRest: The attempt for all receivers is an open one already, and it also finds this one.
    private func send(_ parameters: MessageParameters, isRest: Bool = false) {
        guard isSenderLoggedIn else { return didFailSendingMessage() }

        var attempt = SendAttempt(parameters: parameters, isAnswer: isAnswer, startedAt: Clock.now)
        // On a locked page the group can be another one now than in this message.
        if families.targets.count == 1, let target = families.targets.first, Set(target.receiverIDs) == Set(parameters.recipientIDs) {
            attempt.target = target
        }
        if isAnswer, let sender {
            // What stands there before this press is another message, also with the same text.
            let own = conversation?.messages.filter { $0.authorID == sender.userID } ?? []
            attempt.otherMessageIDs = Set(own.map(\.id))
            if let id = parameters.conversationID { draftWatcher.forgetTaken(in: id, whoseMessagesAre: own, owner: sender) }
            attempt = draftWatcher.knowingOthers(attempt, owner: sender)
        }
        // If the server says no to this one too, the page goes back to what is true now.
        takeAttemptsOfRefusedDraft()
        let earlier = (attempts: openAttempts, sentContent: sentContent, lastSentAt: lastSentAt, isKnownMissing: isKnownMissing)
        lastSentAt = attempt.startedAt
        isKnownMissing = nil
        isSendAgainConfirmed = false
        isSendFailed = true
        // If the app ends now, nobody knows whether the server has the message. So the draft must say it before.
        // The last attempt must be the one of this send. A send to the rest of the receivers belongs to the one to all of them.
        let whole = isRest ? messageParameters() : parameters
        if let index = openAttempts.firstIndex(where: { $0.isSame(as: whole, isAnswer: attempt.isAnswer) }) {
            var known = openAttempts.remove(at: index)
            known.countOneMore()
            // The same people can be behind another receiver now, for example a group.
            if let target = attempt.target { known.target = target }
            openAttempts.append(known)
        } else if !isRest {
            openAttempts.append(attempt)
        }
        sentContent = content
        // On a full phone this fails, and the message must go out all the same.
        try? saveDraft()

        if isAnswer { tellWatcherWhenItArrives() }
        let request = isAnswer
            ? answerInTurn(parameters, attempt) ?? draftWatcher.withBackgroundTime { interactor.addConversationMessage(parameters: parameters) }
            : isInTalk ? createTalk(parameters) : interactor.createConversation(parameters: parameters)

        runningSend = (request, earlier)
        // From here the bubble of the message says how far it is.
        defer { leaveTalkIfSaved(attempt) }
        request
            .receive(on: scheduler)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self, case .failure(let error) = completion else { return }
                    runningSend = nil
                    // For the others the message is there already. So a new try would only get the same answer again.
                    if isRest, error.isBadRequest { return showNotReached(parameters.recipientIDs) }

                    let seconds = Clock.now.timeIntervalSince(attempt.startedAt)
                    let isAnswerMissing = SendAttempt.canHaveArrived(after: error, seconds: seconds)
                    if !isAnswerMissing { (openAttempts, sentContent, lastSentAt, isKnownMissing) = earlier }
                    try? saveDraft()
                    if isAnswerMissing {
                        // A part of a message is there already, so the whole one cannot be refused any more.
                        let isRefusal = !isRest && SendAttempt.isOver(after: error)
                        look(for: messageParameters(), isAfterSend: true, refused: isRefusal ? earlier : nil)
                    } else {
                        didFailSendingMessage()
                    }
                },
                receiveValue: { [weak self] _ in
                    guard let self else { return }
                    didSendMessage(viewController: viewController)
                }
            )
            .store(in: &sending)
    }

    private var isSenderLoggedIn: Bool { sender == env.currentSession }
    /// Also while the nightly download has another account open. The draft of this person can be saved then, but nothing can go out.
    private var isSenderOnScreen: Bool { isSenderLoggedIn || sender == env.root.sessionOnScreen }

    /// Canvas leaves out a person to whom this one may not write.
    private func showNotReached(_ recipientIDs: [String]) {
        draftRecorder?.remove()
        draftRecorder?.end()
        notReachedAlert = ErrorAlertViewModel(
            title: String(localized: "The message was not sent to everybody", bundle: .core),
            message: String(localized: "It was not possible to send it to \(names(of: recipientIDs).withoutFullStop).", bundle: .core)
        )
        state = .data
        isShowingNotReachedAlert = true
    }

    /// Three names, and then only how many others there are.
    private func names(of recipientIDs: [String]) -> String {
        let known = allRecipients.value + selectedRecipients.value
        let people = recipientIDs
            .compactMap { id in known.first { $0.ids == [id] } ?? known.first { $0.ids.contains(id) } }
            .reduce(into: [Recipient]()) { if !$0.contains($1) { $0.append($1) } }
        return PeopleNames.text(people.map(\.displayName))
    }

    func didReadNotReachedAlert() {
        close(viewController)
    }

    private func didSendMessage(
        viewController: WeakViewController,
        text: String? = nil
    ) {
        if isInTalk { return didSendInTalk() }
        let attempt = SendAttempt(parameters: messageParameters(), isAnswer: isAnswer, startedAt: Clock.now)
        let targets = families.targets.filter { Set($0.receiverIDs) == Set(attempt.parameters.recipientIDs) }
        let text = text ?? FamilySender.textOfSuccess(targets, conversationCount: attempt.conversationCount)
        isClosingAfterFamilies = deliveries != nil
        state = .data
        draftRecorder?.remove()
        draftRecorder?.end()
        NotificationCenter.default.post(name: GetUnansweredSentMessages.didSend, object: nil)
        let leftOutCount = draftRecorder.flatMap { draftStore?.leftOutCount(ofDraft: $0.id, of: $0.session) } ?? 0
        // This page closes, and the line belongs on the page that comes back.
        let page = viewController.value.presentingViewController ?? viewController.value.parent
        env.router.dismiss(viewController) { [playSuccess] in
            page?.snackBarOnScreen().showSent(text, leftOutCount: leftOutCount)
            playSuccess()
        }
    }

    private func didFailSendingMessage() {
        state = .data
        _ = takeRefusal()
        isRefusalUntold = false
        Logger.shared.error("ComposeMessageView message failure")
        errorAlert.message = isSenderOnScreen && !isSenderLoggedIn
            ? UnsentComment.notPossibleNow.localizedDescription
            : Self.textIsKept
        SchoolTelemetry.seen(.alert)
        if isInTalk {
            notSentAlert = ErrorAlertViewModel(title: errorAlert.title, message: errorAlert.message)
            return isShowingNotSentAlert = true
        }
        didTapRetry.accept(viewController)
    }

    // MARK: Draft

    private var content: MessageDraft.Content {
        MessageDraft.Content(
            context: selectedContext?.context,
            contextName: selectedContext?.name,
            recipients: selectedRecipients.value,
            subject: subject,
            text: bodyText
        )
    }

    /// Before the message goes out, the app can still read something. If the page closes then, nothing goes out any more, and a normal draft
    /// would not say that.
    private var isNotSentYet: Bool { isSendFailed || isSending }

    private func didApplyChanges() -> Bool {
        content != untouched || hasAddedGuardian || !attachments.isEmpty || missingFileCount > 0 || isNotSentYet
    }

    /// The app never adds a guardian by itself, so this is always a choice of the teacher. It also counts if the opened draft has it already:
    /// a draft without any change would be deleted. Without receivers it has no meaning.
    private var hasAddedGuardian: Bool {
        !families.addedGuardianIDs.isEmpty && !selectedRecipients.value.isEmpty
    }

    /// The person has only looked at a draft. It stays as it is, so there is nothing to ask.
    private var isDraftAsOpened: Bool {
        guard let opened = draftRecorder?.opened else { return false }
        return content == opened.content
            && sendIndividual == opened.isIndividual
            && families.isAsOpened
            && (missingFileCount > 0 || attachments.map(\.shownName).sorted() == opened.attachments.map(\.name).sorted())
    }

    private func restore(_ draft: MessageDraft) {
        insertedSignature = draft.signature
        isSendFailed = draft.isSendFailed
        openAttempts = draft.attempts
        // If nobody can have it, the person can still change the receivers. The old list would go to those of before.
        deliveries = draft.deliveries?.contains(where: \.canBeOnServer) == true ? draft.deliveries : nil
        lastSentAt = draft.lastSentAt
        sentContent = draft.sentContent
        isKnownMissing = draft.isKnownMissing
        missingFileCount = draft.attachments.count
        for attachment in draft.attachments {
            let file = interactor.restore(attachment, copy: attachment.copy.flatMap { draftRecorder?.url(ofCopy: $0) })
            if let file, let copy = attachment.copy { draftRecorder?.keep(copy, for: file) }
        }

        guard let id = draft.conversationID else { return }
        // The person can press the button to send before the server answers.
        let saved: Conversation? = env.database.viewContext.first(where: #keyPath(Conversation.id), equals: id)
        if let saved { didFind(saved) }
        loadConversation(id, ignoreCache: saved?.audience.isEmpty != false).store(in: &subscriptions)
    }

    /// - parameters:
    ///   - didEnd: Also if there was no answer.
    private func loadConversation(_ id: String, ignoreCache: Bool, didEnd: @escaping () -> Void = {}) -> AnyCancellable {
        ReactiveStore(useCase: GetConversation(id: id), environment: env)
            .getEntities(ignoreCache: ignoreCache)
            .replaceError(with: [])
            .sink { [weak self] found in
                if let conversation = found.first { self?.didFind(conversation) }
                didEnd()
            }
    }

    /// The conversation of an opened draft, or once more the one of this page.
    private func didFind(_ conversation: Conversation) {
        self.conversation = conversation
        if let includedIDs = draftRecorder?.opened?.includedMessageIDs {
            includedMessages = conversation.messages.filter { includedIDs.contains($0.id) }
        }
        stops?.update(conversation)
    }

    private func bindDraft() {
        guard draftRecorder != nil else { return }
        $attachments
            .sink { [weak self] files in
                if let self, files.count >= missingFileCount { missingFileCount = 0 }
            }
            .store(in: &subscriptions)
        // Also for a person who writes without a pause. The change comes after this signal, so it must not be read at once.
        objectWillChange
            .filter { [weak self] in self.map { Clock.now.timeIntervalSince($0.lastDraftSaveAt) > 10 } ?? false }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in try? self?.saveDraft() }
            .store(in: &subscriptions)
        objectWillChange
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] in try? self?.saveDraft() }
            .store(in: &subscriptions)
        // The teacher cannot send now, and perhaps goes away.
        families.$state
            .filter { $0 == .failed }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in try? self?.saveDraft() }
            .store(in: &subscriptions)
        NotificationCenter.default
            .publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in try? self?.saveDraft() }
            .store(in: &subscriptions)
    }

    /// The page has the draft of a send that an earlier page has begun. If the server refuses that send now, only the watcher hears it, and it
    /// writes it into the draft.
    private func bindRefusal() {
        guard isWaitingForAnswer, deliveries == nil else { return }
        NotificationCenter.default
            .publisher(for: MessageDraftStore.didChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.lookForRefusal() }
            .store(in: &subscriptions)
    }

    private func lookForRefusal() {
        guard !isSending, takeRefusal() else { return }
        isRefusalUntold = true
        tellRefusal()
        guard isRefusalUntold else { return }
        // No signal comes when the page of a file closes.
        refusalTimer = Timer.publish(every: 0.6, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.tellRefusal() }
    }

    /// iOS shows only one question or list at a time. So the person hears it after the other one is closed.
    private func tellRefusal() {
        guard isRefusalUntold, hasPage, !isSending, !hasOpenQuestionOrList else { return }
        didFailSendingMessage()
    }

    private var hasOpenQuestionOrList: Bool {
        let questions = [
            isShowingErrorDialog, isShowingNoAnswerAlert, isShowingSendAgainDialog, isShowingCancelDialog, isShowingDeleteDialog,
            isShowingNotAllAlert, isShowingNotReachedAlert, isShowingFileNotSavedAlert, isShowingFileNotAddedAlert, isShowingNotSavedAlert,
            isShowingSaveErrorAlert
        ]
        // Also an open file, and a question that is still on its way out.
        let hasPageOnTop = viewController.value.presentedViewController != nil
        return hasPageOnTop || questions.contains(true) || openedList != nil || openedNames != nil || families.openedFamily != nil
    }

    /// Not while the page sends: the receivers of the press belong to the message that waits.
    /// - returns: True if the page has said until now that the message waits.
    private func takeRefusal() -> Bool {
        guard isWaitingForAnswer else { return false }
        takeAttemptsOfRefusedDraft()
        // An older send of the same message, or a new one, can still arrive. If the server did not have it after the waiting, it is not expected.
        let isOver = lastSentAt.map { Clock.now.timeIntervalSince($0) >= MessageDraft.waitingTime } ?? true
        guard wasRefused, lastSentAt == nil || sentContent != content || isKnownMissing == true && isOver else { return false }
        isWaitingForAnswer = false
        return true
    }

    /// Without this, the next save of the page would bring the refused send back.
    private func takeAttemptsOfRefusedDraft() {
        // The draft must be another one than this page has saved, and the page must not have sent it again: on a full phone, that send is only
        // here.
        guard isWaitingForAnswer, let draftRecorder, let saved = draftRecorder.saved, lastSentAt == saved.lastSentAt,
              let draft = draftStore?.allDrafts(of: draftRecorder.session).first(where: { $0.id == saved.id }),
              draft.lastSentAt != saved.lastSentAt
        else { return }
        (openAttempts, sentContent, lastSentAt, isKnownMissing) = (draft.attempts, draft.sentContent, draft.lastSentAt, draft.isKnownMissing)
        wasRefused = true
    }

    private func saveDraft() throws {
        do {
            try saveDraftNow()
            if isSaveFailing { isSaveFailing = false }
        } catch {
            // Each change of this page is a reason to save again, so only a real one may come from here.
            if isInTalk, !isSaveFailing { isSaveFailing = true }
            throw error
        }
    }

    private func saveDraftNow() throws {
        // After a logout the drafts of this person are gone, and they must not come back. It is an error, or the page would close as if
        // the message was saved.
        lastDraftSaveAt = Clock.now
        guard let draftRecorder, isSenderOnScreen else { throw NSError.internalError() }
        guard didApplyChanges() else { return draftRecorder.remove() }

        // The files of an opened draft come a moment later. Without them the save would delete their copies.
        let opened = draftRecorder.opened
        let files: (attachments: [MessageDraft.Attachment], isComplete: Bool) = missingFileCount > 0
            ? (opened?.attachments ?? [], true)
            : draftRecorder.attachments(for: attachments, isFromCanvas: interactor.isFromCanvas)
        // The app can add something to a draft of an earlier version. A look at it must not bring it to the top of the list.
        let copies = { (files: [MessageDraft.Attachment]?) in (files ?? []).compactMap(\.copy).sorted() }
        let isOnlyRead = isDraftAsOpened
            && isNotSentYet == opened?.isSendFailed
            && lastSentAt == opened?.lastSentAt
            // Two photos can have the same name.
            && copies(files.attachments) == copies(opened?.attachments)
            // Without an attempt, the page has none of them any more.
            && (deliveries == nil || deliveries == opened?.deliveries)
        try draftRecorder.save(MessageDraft(
            id: draftRecorder.id,
            owner: .init(session: draftRecorder.session),
            kind: kind,
            conversationID: opened?.conversationID ?? conversation?.id,
            messageID: opened?.messageID ?? messageID,
            includedMessageIDs: opened?.includedMessageIDs ?? includedMessages.map { $0.id },
            disabledFields: DisabledMessageFieldOptions(
                contextDisabled: isContextDisabled,
                recipientsDisabled: isRecipientsDisabled,
                subjectDisabled: isSubjectDisabled,
                messageDisabled: isMessageDisabled,
                individualDisabled: isIndividualDisabled
            ),
            alwaysShowRecipients: alwaysShowRecipients,
            teacherOnly: teacherOnly,
            changedAt: isOnlyRead ? opened?.changedAt ?? Clock.now : Clock.now,
            isSendFailed: isNotSentYet,
            content: content,
            untouched: untouched,
            signature: insertedSignature,
            isIndividual: sendIndividual,
            addedGuardianIDs: families.addedGuardianIDs,
            receiversOfBefore: families.draftOfBefore,
            attachments: files.attachments,
            // The app can have learned of other messages while the page was open.
            attempts: sender.map { owner in openAttempts.map { draftWatcher.knowingOthers($0, owner: owner) } } ?? openAttempts,
            deliveries: deliveries,
            lastSentAt: lastSentAt,
            sentContent: sentContent,
            isKnownMissing: isKnownMissing,
            hasOnlyLeftOutFiles: opened?.hasOnlyLeftOutFiles,
            sentDraftID: opened?.sentDraftID
        ))
        // The text is safe now. The person must still hear that a file is not.
        if !files.isComplete { throw MessageDraftRecorder.FileNotSaved() }
    }

    private func closeOrAsk(_ viewController: WeakViewController) {
        if isClosingAfterFamilies { return }
        if isSending {
            guard isSendSlow else { return }
            guard canLeaveTheSend else { return isShowingSaveErrorAlert = true }
            leaveTheSendToTheWatcher()
            return close(viewController)
        }
        if isDraftAsOpened {
            // An upload can have come to its end in the meantime.
            try? saveDraft()
            close(viewController)
        } else if didApplyChanges() {
            isShowingCancelDialog = true
        } else {
            draftRecorder?.remove()
            close(viewController)
        }
    }

    func saveDraftButtonDidTap(_ viewController: WeakViewController) {
        do {
            try saveDraft()
            close(viewController)
        } catch {
            let isTextSaved = error is MessageDraftRecorder.FileNotSaved
            // The question must be gone first, or the page can miss this.
            scheduler.schedule { [weak self] in
                if isTextSaved {
                    self?.isShowingFileNotSavedAlert = true
                } else {
                    self?.isShowingNotSavedAlert = true
                }
            }
        }
    }

    /// The draft keeps the name of the file, so the person sees later what is not there.
    func closeWithoutFileButtonDidTap(_ viewController: WeakViewController) {
        close(viewController)
    }

    /// Nobody may be locked in, also if the phone stays full.
    func closeWithoutSavingButtonDidTap(_ viewController: WeakViewController) {
        close(viewController)
    }

    func isGone(_ file: File) -> Bool {
        draftRecorder?.isGone(file) ?? false
    }

    /// The person adds a file again that is gone. Its row has nothing more to say when the new one is in the list, and not before:
    /// without any row the message could go out without its file. Each new photo has the same name, so for that one the person decides.
    private func goneFile(named name: String) -> File? {
        if PickedMedia.canBeGiven(name) { return nil }
        return attachments.first { $0.shownName == name && isGone($0) }
    }

    func deleteDraftButtonDidTap(_ viewController: WeakViewController) {
        draftRecorder?.remove()
        guard openAttempts.isEmpty, !isPartlySent else {
            // If the message has arrived all the same, its files must stay on the server.
            return close(viewController)
        }
        draftRecorder?.end()
        interactor.cancel()
        env.router.dismiss(viewController)
    }

    /// The uploads stop, and the draft on the phone goes on with them when it is opened again.
    private func close(_ viewController: WeakViewController) {
        draftRecorder?.end()
        if isInTalk {
            // The conversation stays open.
            interactor.release()
            didLeaveTalk?(false)
            return
        }
        env.router.dismiss(viewController) { [interactor] in interactor.release() }
    }

    private func didCloseBySwipe() {
        if isSending {
            leaveTheSendToTheWatcher()
        } else if isDraftAsOpened {
            try? saveDraft()
        } else if !didApplyChanges() {
            draftRecorder?.remove()
        }
        draftRecorder?.end()
        interactor.release()
    }

    /// As after "Save Draft": the person finds the message in the list of drafts, and it is not open any more.
    func willCloseForAnotherUser() {
        isSendingAfterNames = false
        isStoppedAfterNames = false
        // After a logout there is no draft, and nobody waits for the answer.
        let isSaved = (try? saveDraft()) != nil
        if isSending, isSaved { leaveTheSendToTheWatcher() }
        draftRecorder?.end()
        interactor.release()
    }
}
