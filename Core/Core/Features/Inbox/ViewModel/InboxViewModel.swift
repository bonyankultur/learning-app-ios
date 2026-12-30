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

import Combine
import SwiftUI

public class InboxViewModel: ObservableObject {
    // MARK: - Outputs
    @Published public private(set) var state: StoreState = .loading
    @Published private(set) var isNotUpdated = false
    @Published public private(set) var messages: [InboxMessageListItemViewModel] = []
    /// The messages that wait on this phone. They stand above the others, whatever filter is chosen.
    @Published private(set) var drafts: [InboxMessageListItemViewModel] = []
    @Published var isShowingDeleteDraftDialog = false
    let deleteDraftAlert = ConfirmationAlertViewModel(
        title: String(localized: "Delete this message?", bundle: .core),
        message: String(localized: "You cannot get it back.", bundle: .core),
        cancelButtonTitle: String(localized: "Cancel", bundle: .core),
        confirmButtonTitle: String(localized: "Delete", bundle: .core),
        isDestructive: true
    )
    @Published public private(set) var scope: InboxMessageScope = DefaultScope
    @Published public private(set) var course: String = String(localized: "All Courses", bundle: .core)
    @Published public private(set) var courses: [InboxCourse] = []
    @Published public private(set) var hasNextPage = false
    @available(iOS, deprecated: 26)
    @Published public var isShowingScopeSelector = false
    @available(iOS, deprecated: 26)
    @Published public var isShowingCourseSelector = false
    @Published public var isShowMenuButton: Bool = true
    /// On an iPad, the buttons of the page can stand beside the tabs. The page has no bar then.
    @Published var hasButtonsInTopRow = false
    @Published public var selectedMessageId: String?
    public let snackBarViewModel = SnackBarViewModel()
    public let scopes = InboxMessageScope.allCases
    public let emptyState: (scene: PandaScene, title: String, text: String)
    /// True in the child's view. It shows the messages, but it has no buttons to write, delete or archive one, and no drafts.
    let isReadOnly: Bool

    // MARK: - Inputs
    public let refreshDidTrigger = PassthroughSubject<() -> Void, Never>()
    public let menuDidTap = PassthroughSubject<WeakViewController, Never>()
    public let newMessageDidTap = PassthroughSubject<WeakViewController, Never>()
    public let messageDidTap = PassthroughSubject<(messageID: String, controller: WeakViewController), Never>()
    public let scopeDidChange = CurrentValueSubject<InboxMessageScope, Never>(DefaultScope)
    public let courseDidChange = CurrentValueSubject<InboxCourse?, Never>(nil)
    public let updateState = PassthroughSubject<(messageId: String, state: ConversationWorkflowState), Never>()
    public let contentDidScrollToBottom = PassthroughSubject<Void, Never>()
    let draftDidTap = PassthroughSubject<(id: String, controller: WeakViewController), Never>()
    let deleteDraftDidTap = PassthroughSubject<String, Never>()
    public let didTapStar = PassthroughSubject<(Bool, String), Never>()

    /// The page shows the newest row again: it has appeared, or the person has scrolled up.
    var didArriveAtNewest: () -> Void = {}
    /// The last `loadNewest` has not brought the rows.
    private(set) var hasMissedNewest = false

    // MARK: - Private State
    private static let DefaultScope: InboxMessageScope = .inbox
    private let messageInteractor: InboxMessageInteractor
    private let favouriteInteractor: InboxMessageFavouriteInteractor
    private let inboxSettingsInteractor: InboxSettingsInteractor
    private var subscriptions = Set<AnyCancellable>()
    private var isLoadingNextPage = CurrentValueSubject<Bool, Never>(false)
    private let env: AppEnvironment
    private let draftStore: MessageDraftStore
    private let draftWatcher: MessageDraftWatcher
    /// Whose list this is. The app can change to another account while the page is open, for example for a download at night.
    private let session: LoginSession?

    // MARK: - Init
    public convenience init(
        messageInteractor: InboxMessageInteractor,
        favouriteInteractor: InboxMessageFavouriteInteractor,
        inboxSettingsInteractor: InboxSettingsInteractor,
        env: AppEnvironment
    ) {
        self.init(
            messageInteractor: messageInteractor,
            favouriteInteractor: favouriteInteractor,
            inboxSettingsInteractor: inboxSettingsInteractor,
            env: env,
            draftStore: MessageDraftStore()
        )
    }

    init(
        messageInteractor: InboxMessageInteractor,
        favouriteInteractor: InboxMessageFavouriteInteractor,
        inboxSettingsInteractor: InboxSettingsInteractor,
        env: AppEnvironment,
        draftStore: MessageDraftStore,
        draftWatcher: MessageDraftWatcher = .shared
    ) {
        self.draftStore = draftStore
        self.draftWatcher = draftWatcher
        let session = env.sessionOfNewPage
        let isReadOnly = session?.canWriteMessages == false
        self.session = session
        self.isReadOnly = isReadOnly
        self.emptyState = (
            scene: SpacePanda(),
            title: String(localized: "No Messages", bundle: .core),
            text: isReadOnly ? "" : String(localized: "Tap the \"+\" to create a new conversation", bundle: .core)
        )
        self.messageInteractor = messageInteractor
        self.favouriteInteractor = favouriteInteractor
        self.inboxSettingsInteractor = inboxSettingsInteractor
        self.isShowMenuButton = !messageInteractor.isParentApp
        self.env = env

        bindInputsToDataSource()
        bindDataSourceOutputsToSelf()
        bindUserActionsToOutputs()
        subscribeToTapEvents(router: env.router)
        bindDrafts()
    }

    // MARK: - Drafts

    private func bindDrafts() {
        guard !isReadOnly else { return }
        if let session { draftStore.removeUnfinished(of: session) }
        showDrafts()
        NotificationCenter.default
            .publisher(for: MessageDraftStore.didChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.showDrafts() }
            .store(in: &subscriptions)
        // Before the first unlock of the phone they cannot be read.
        NotificationCenter.default
            .publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in self?.showDrafts() }
            .store(in: &subscriptions)

        draftDidTap
            .sink { [weak self] id, controller in self?.open(draftID: id, from: controller) }
            .store(in: &subscriptions)
        // The new list can have the message already, and then its waiting row would stand beside it. The page itself asks when it opens.
        scopeDidChange.removeDuplicates().dropFirst().map { _ in }
            .merge(with: courseDidChange.map { $0?.context }.removeDuplicates().dropFirst().map { _ in })
            .sink { [draftWatcher] in draftWatcher.look() }
            .store(in: &subscriptions)
        deleteDraftDidTap
            .handleEvents(receiveOutput: { [weak self] _ in self?.isShowingDeleteDraftDialog = true })
            .map { [deleteDraftAlert] id in deleteDraftAlert.userConfirmation(value: id) }
            .switchToLatest()
            .sink { [weak self] id in self?.delete(draftID: id) }
            .store(in: &subscriptions)
    }

    /// What the page says in the state `error`.
    var loadFailure: LoadFailure { LoadFailure(messageInteractor.error) }

    func retryAfterError() {
        // The refresh starts a moment later.
        state = .loading
        refreshDidTrigger.send {}
    }

    /// A message without an answer can have arrived since.
    func pageDidAppear() {
        draftWatcher.look()
        // The page is not in the window yet.
        DispatchQueue.main.async { [weak self] in self?.didArriveAtNewest() }
    }

    /// Somebody has written. This loads at once, and without the ring of a pull.
    func loadNewest(mayWrite: @escaping (@escaping (Bool) -> Void) -> Void, completion: @escaping () -> Void) {
        draftWatcher.look()
        messageInteractor
            .loadNewest(mayWrite: mayWrite)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isThere in
                self?.hasMissedNewest = !isThere
                completion()
            }
            .store(in: &subscriptions)
    }

    private var savedDrafts: [MessageDraft] {
        // Files that did not arrive with a message wait at that message.
        session.map { draftStore.drafts(of: $0).filter { $0.hasOnlyLeftOutFiles != true } } ?? []
    }

    private func showDrafts() {
        let new = savedDrafts.map { InboxMessageListItemViewModel(draft: $0, isSending: FamilySendCenter.shared.isRunning($0.id)) }
        if new != drafts { drafts = new }
    }

    private func open(draftID: String, from controller: WeakViewController) {
        guard session == env.sessionOfNewPage, let draft = savedDrafts.first(where: { $0.id == draftID }) else { return }
        if let id = talkID(of: draft) { return messageDidTap.send((messageID: id, controller: controller)) }
        env.router.show(
            ComposeMessageAssembly.makeComposeMessageViewController(options: ComposeMessageOptions(draft: draft), env: env),
            from: controller,
            options: .modal(.automatic, isDismissable: false, embedInNav: true, addDoneButton: false, animated: true)
        )
    }

    /// Where the person has left the text of an answer: in the field of its talk, with the line that says who gets it.
    /// - returns: Nil if the talk could not show the whole draft. The page of the letter shows each one.
    private func talkID(of draft: MessageDraft) -> String? {
        guard MessageDetailsAssembly.opensDraft, let session, let id = draft.conversationID, draft.attempts.isEmpty,
              // The field opens with the last one only.
              draftStore.lastDraft(inConversation: id, of: session)?.id == draft.id,
              // Without a network, a talk that this phone does not have would stay empty.
              let talk: Conversation = env.database.viewContext.first(where: #keyPath(Conversation.id), equals: id),
              !talk.messages.isEmpty, !talk.cannotReply,
              // The talk takes out who is not in it.
              Set(draft.content.recipients.flatMap(\.ids)).isSubset(of: talk.audience.map(\.id) + [session.userID])
        else { return nil }
        return id
    }

    private func delete(draftID: String) {
        guard let session, let draft = savedDrafts.first(where: { $0.id == draftID }) else { return }
        FamilySendCenter.shared.stop(draftID)
        draftStore.remove(draftID, of: session)
        // If the message has arrived all the same, its files must stay on the server.
        guard !draft.canBeOnServer, session == env.currentSession else { return }
        draft.attachments
            .filter { !$0.isFromCanvas }
            .compactMap(\.id)
            .forEach { DeleteFile(fileID: $0).fetch(environment: env) }
    }

    private func bindUserActionsToOutputs() {
        scopeDidChange
            .assign(to: &$scope)
        courseDidChange
            .map { $0?.nameWithClass }
            .replaceNil(with: String(localized: "All Courses", bundle: .core))
            .assign(to: &$course)

        let interactor = self.messageInteractor
        let isLoadingNextPage = self.isLoadingNextPage

        contentDidScrollToBottom
            .filter { interactor.hasNextPage.value && !isLoadingNextPage.value }
            .handleEvents(receiveOutput: { isLoadingNextPage.send(true) })
            .delay(for: .seconds(1), scheduler: RunLoop.main)
            .flatMap { interactor.loadNextPage() }
            .sink { isLoadingNextPage.send(false) }
            .store(in: &subscriptions)
    }

    private func bindDataSourceOutputsToSelf() {
        messageInteractor.state
            .assign(to: &$state)
        messageInteractor.isNotUpdated
            .assign(to: &$isNotUpdated)
        messageInteractor.messages
            .map { messages in
                messages.map {
                    InboxMessageListItemViewModel(message: $0)
                }
            }
            .assign(to: &$messages)
        messageInteractor.courses
            .assign(to: &$courses)
        messageInteractor.hasNextPage
            .assign(to: &$hasNextPage)

        // Prefetch inbox settings value so cached value will be loaded on the compose screen
        inboxSettingsInteractor.signature
            .sink()
            .store(in: &subscriptions)
    }

    private func bindInputsToDataSource() {
        let interactor = self.messageInteractor
        courseDidChange
            .map { $0?.context }
            .removeDuplicates()
            .map { interactor.setContext($0) }
            .sink()
            .store(in: &subscriptions)
        scopeDidChange
            .removeDuplicates()
            .map { interactor.setScope($0) }
            .flatMap { _ in
                interactor.refresh()
                    .receive(on: DispatchQueue.main)
            }
            .sink()
            .store(in: &subscriptions)
        refreshDidTrigger
            // Else the message that has arrived and its waiting row stand in the list together.
            .handleEvents(receiveOutput: { [draftWatcher] _ in draftWatcher.look() })
            .delay(for: .seconds(1), scheduler: RunLoop.main)
            .flatMap { refreshCompletion in
                interactor
                    .refresh()
                    .receive(on: DispatchQueue.main)
                    .handleEvents(receiveOutput: { refreshCompletion() })
            }
            .sink()
            .store(in: &subscriptions)
        updateState
            .compactMap { (messageId, state) -> (message: InboxMessageListItem, state: ConversationWorkflowState)? in
                // Since the UI doesn't work directly with CoreData objects we must retreive it by its id
                let message = interactor.messages.value.first {
                    $0.messageId == messageId
                }
                guard let message = message else {
                    return nil
                }
                return (message: message, state: state)
            }
            .map { interactor.updateState(message: $0.message, state: $0.state) }
            .sink()
            .store(in: &subscriptions)

        didTapStar
            .flatMap { [favouriteInteractor] starred, messageId in
                favouriteInteractor.updateStarred(to: starred, messageId: messageId)
            }
            .flatMap { [messageInteractor] _ in
                messageInteractor.refresh()
                    .receive(on: DispatchQueue.main)
            }
            .sink()
            .store(in: &subscriptions)
    }

    private func subscribeToTapEvents(router: Router) {
        menuDidTap
            .sink { [router] source in
                router.route(to: "/profile", from: source, options: .modal())
            }
            .store(in: &subscriptions)
        newMessageDidTap
            .sink { [router, messageInteractor, env] source in
                // In the parent app we need a different logic for student context picker
                if messageInteractor.isParentApp {
                    if let bottomSheet = router.match("/conversations/new_message") {
                        router.show(bottomSheet, from: source, options: .modal())
                    }
                } else {
                    router.show(
                        ComposeMessageAssembly.makeComposeMessageViewController(env: env),
                        from: source,
                        options: .modal(.automatic, isDismissable: false, embedInNav: true, addDoneButton: false, animated: true)
                    )
                }
            }
            .store(in: &subscriptions)
        messageDidTap
            .flatMap { [weak self] (messageID, controller) in
                let message = self?.messageInteractor.messages.value.first {
                    $0.messageId == messageID
                }
                // The row can also be older than the server. Then the talk finds that out when it has loaded.
                guard let message, let self, message.state == .unread else { return Just((messageID, controller)).eraseToAnyPublisher() }

                return self.messageInteractor.updateState(message: message, state: .read).map {
                    (messageID, controller)
                }.eraseToAnyPublisher()
            }
            .sink { [router, scopeDidChange, messageInteractor] (id, controller) in
                self.selectedMessageId = id
                let isUnanswered = messageInteractor.messages.value.first { $0.messageId == id }?.isUnansweredUnderAll == true
                let openedFromSentFilter = scopeDidChange.value == .sent || isUnanswered
                router.route(
                    to: "/conversations/\(id)",
                    userInfo: ["allowArchive": !openedFromSentFilter],
                    from: controller,
                    options: .detail
                )
            }
            .store(in: &subscriptions)
    }
}
