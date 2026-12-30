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
import Foundation

public class InboxMessageInteractorLive: InboxMessageInteractor {
    // MARK: - Outputs
    public let state = CurrentValueSubject<StoreState, Never>(.loading)
    public let messages = CurrentValueSubject<[InboxMessageListItem], Never>([])
    public let courses = CurrentValueSubject<[InboxCourse], Never>([])
    public let hasNextPage = CurrentValueSubject<Bool, Never>(false)

    public let isParentApp: Bool
    public var error: Error? { messageListStore.error }
    public var isNotUpdated: AnyPublisher<Bool, Never> { messageListStore.notUpdatedPublisher }

    // MARK: - Private State
    private var subscriptions = Set<AnyCancellable>()
    private let env: AppEnvironment

    private var messagesRequest: APITask?
    private let messageListUseCase: GetInboxMessageList
    private let messageListStore: Store<GetInboxMessageList>
    private let courseListStore: Store<GetInboxCourseList>
    private let tabBarCountUpdater: TabBarMessageCountUpdater
    private let messageListStateUpdater: MessageListStateUpdater
    /// Whose list this is. The download at night can have another account open.
    private let session: LoginSession?
    private let isLoadingNextPage = CurrentValueSubject<Bool, Never>(false)

    public init(env: AppEnvironment,
                tabBarCountUpdater: TabBarMessageCountUpdater,
                messageListStateUpdater: MessageListStateUpdater) {
        let currentUserId = env.currentSession?.userID ?? ""
        self.session = env.currentSession
        self.env = env
        self.tabBarCountUpdater = tabBarCountUpdater
        self.messageListStateUpdater = messageListStateUpdater
        self.messageListUseCase = GetInboxMessageList(currentUserId: currentUserId)
        self.messageListStore = env.subscribe(messageListUseCase)
        self.courseListStore = env.subscribe(GetInboxCourseList())
        self.isParentApp = env.app == .parent

        messageListStore
            .allObjects
            .combineLatest(
                messageListStore.hasNextPagePublisher.removeDuplicates(),
                // In the same order as the pages, or a row could show for a moment.
                isLoadingNextPage.receive(on: DispatchQueue.main).removeDuplicates()
            )
            .map { rows, hasNextPage, isLoading in Self.rowsToShow(rows, hasOlderRows: hasNextPage || isLoading) }
            .subscribe(messages)
            .store(in: &subscriptions)

        messageListStore
            .statePublisher
            .subscribe(state)
            .store(in: &subscriptions)

        messageListStore
            .hasNextPagePublisher
            .subscribe(hasNextPage)
            .store(in: &subscriptions)

        courseListStore
            .allObjects
            .subscribe(courses)
            .store(in: &subscriptions)

        NotificationCenter.default
            .publisher(for: GetUnansweredSentMessages.didSend)
            // The page and the sender can both say it.
            .debounce(for: .seconds(0.5), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.loadUnansweredMessages(force: true) }
            .store(in: &subscriptions)

        messageListStore.refresh()
        loadUnansweredMessages()
        courseListStore.exhaust()
        UnreadMessageCount.shared.ask(env: env)
    }

    // MARK: - Sent messages without an answer

    /// If this fails, the rows stay as they are. The list itself says when the server does not answer.
    private func loadUnansweredMessages(force: Bool = false) {
        // The child's view shows only what the server gives for it.
        guard messageListUseCase.messageScope == .inbox, let session, session == env.currentSession, session.canWriteMessages else { return }
        GetUnansweredSentMessages(context: messageListUseCase.context, currentUserID: session.userID)
            .fetch(environment: env, force: force)
    }

    /// Older rows of others can still come. So a sent message waits until the list has come to its date, and nothing jumps.
    static func rowsToShow(_ rows: [InboxMessageListItem], hasOlderRows: Bool) -> [InboxMessageListItem] {
        guard hasOlderRows, let oldestDate = rows.filter({ !$0.isUnansweredUnderAll }).compactMap(\.dateRaw).min() else { return rows }
        return rows.filter { !$0.isUnansweredUnderAll || $0.dateRaw.map { $0 >= oldestDate } == true }
    }

    // MARK: - Inputs

    public func refresh() -> Future<Void, Never> {
        Future<Void, Never> { [self] promise in
            self.courseListStore.exhaust(force: true)
            self.loadUnansweredMessages(force: true)
            UnreadMessageCount.shared.ask(env: self.env)
            self.messageListStore.refreshWithFuture(force: true)
                .sink { _ in promise(.success(())) }
                .store(in: &self.subscriptions)
        }
    }

    public func loadNewest(mayWrite: @escaping (@escaping (Bool) -> Void) -> Void) -> Future<Bool, Never> {
        Future { [self] promise in
            guard session == env.currentSession else { return promise(.success(false)) }
            let loadAll = { [self] in
                messageListStore.refresh(force: true) { [weak messageListStore] _ in promise(.success(messageListStore?.error == nil)) }
            }
            // Nothing stands in the list that could jump, and only the store can end its other states.
            guard state.value == .data else { return _ = loadAll() }

            // The person can choose another filter while this is on its way.
            let list = GetInboxMessageList(currentUserId: session?.userID ?? "")
            list.messageScope = messageListUseCase.messageScope
            list.context = messageListUseCase.context
            let useCase = GetNewestInboxMessages(list: list, mayWrite: mayWrite)
            useCase.fetch(environment: env, force: true) { _, _, error in
                performUIUpdate {
                    if useCase.hasGap { return _ = loadAll() }
                    promise(.success(error == nil))
                }
            }
        }
    }

    public func setContext(_ context: Context?) -> Future<Void, Never> {
        Future<Void, Never> { [self, messageListUseCase, messageListStore, messages, state] promise in
            messageListUseCase.context = context
            messageListStore.resetNextPage()
            messageListStore.setScope(messageListUseCase.scope)

            if messageListStore.isCachedDataExpired {
                messages.send([])
                state.send(.loading)
            }

            messageListStore.refresh()
            loadUnansweredMessages()
            promise(.success(()))
        }
    }

    public func setScope(_ scope: InboxMessageScope) -> Future<Void, Never> {
        Future<Void, Never> { [self, messageListUseCase, messageListStore, messages, state] promise in
            messageListUseCase.messageScope = scope
            messageListStore.resetNextPage()
            messageListStore.setScope(messageListUseCase.scope)

            if messageListStore.isCachedDataExpired {
                messages.send([])
                state.send(.loading)
            }

            messageListStore.refresh()
            loadUnansweredMessages()
            promise(.success(()))
        }
    }

    public func updateState(message: InboxMessageListItem,
                            state: ConversationWorkflowState)
    -> Future<Void, Never> {
        Future<Void, Never> { promise in
            self.uploadWorkflowStateToAPI(messageId: message.messageId, state: state, changesCount: (message.state == .unread) != (state == .unread))
            self.updateWorkflowStateLocally(message: message, newState: state)
            promise(.success(()))
        }
    }

    public func loadNextPage() -> Future<Void, Never> {
        Future<Void, Never> { promise in
            self.isLoadingNextPage.send(true)
            self.messageListUseCase.question = .init(of: self.session)
            self.messageListStore.getNextPage { _ in
                self.isLoadingNextPage.send(false)
                promise(.success(()))
            }
        }
    }

    // MARK: - Private Helpers

    private func uploadWorkflowStateToAPI(messageId: String, state: ConversationWorkflowState, changesCount: Bool) {
        let request = PutConversationRequest(id: messageId, workflowState: state)
        let didArrive = changesCount ? UnreadMessageCount.shared.changeWillGoOut(env: env) : {}
        let stateDidArrive = ConversationNews.shared.stateWillChange(to: state, in: messageId, of: session)
        env.api.makeRequest(request, callback: { _, _, error in
            stateDidArrive(error == nil)
            didArrive()
        })
    }

    private func updateWorkflowStateLocally(message: InboxMessageListItem, newState: ConversationWorkflowState) {
        guard let context = message.managedObjectContext else { return }
        messageListUseCase.invalidateCaches(in: context)
        tabBarCountUpdater.updateBadgeCount(oldState: message.state, newState: newState)
        messageListStateUpdater.update(message: message, newState: newState)
    }
}
