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
import Foundation

public class MessageDetailsInteractorLive: MessageDetailsInteractor {
    // MARK: - Outputs
    public var state = CurrentValueSubject<StoreState, Never>(.loading)
    public var subject = CurrentValueSubject<String, Never>("")
    public var messages = CurrentValueSubject<[ConversationMessage], Never>([])
    public var conversation = CurrentValueSubject<[Conversation], Never>([])
    public var starred = CurrentValueSubject<Bool, Never>(false)
    public var userMap: [String: ConversationParticipant] = [:]

    // MARK: - Private
    private var subscriptions = Set<AnyCancellable>()
    private let env: AppEnvironment
    private let conversationID: String
    private let conversationStore: Store<GetConversation>
    private let session: LoginSession?
    public var error: Error? { conversationStore.error }
    public var isNotUpdated: AnyPublisher<Bool, Never> { conversationStore.notUpdatedPublisher }

    public init(env: AppEnvironment, conversationID: String) {
        self.env = env
        self.conversationID = conversationID
        self.session = env.currentSession
        self.conversationStore = env.subscribe(GetConversation(id: conversationID))

        // The store says "loading" until the server answers, and that can last a minute. The saved messages stand there in the meantime. A
        // conversation that only the list has saved has none, and then the page still waits.
        conversationStore
            .statePublisher
            .combineLatest(conversationStore.allObjects)
            .map { state, saved in state == .loading && saved.first?.messages.isEmpty == false ? .data : state }
            .subscribe(state)
            .store(in: &subscriptions)

        conversationStore
            .allObjects
            .subscribe(conversation)
            .store(in: &subscriptions)

        conversationStore
            .allObjects
            .map {
                $0.first?.subject ?? String(localized: "No Subject", bundle: .core)
            }
            .subscribe(subject)
            .store(in: &subscriptions)

        conversationStore
            .allObjects
            .map {
                $0.first?.participants.forEach { self.userMap[ $0.id ] = $0 }
                return $0.first?.messages ?? []
            }
            .subscribe(messages)
            .store(in: &subscriptions)

        conversationStore
            .allObjects
            .compactMap { $0.first?.starred }
            .subscribe(starred)
            .store(in: &subscriptions)

        ConversationNews.shared.didOpen(conversationID, of: session)
        // The saved messages count as new for two hours, but somebody can have written since.
        load {}
    }

    // MARK: - Inputs
    public func refresh() -> Future<Void, Never> {
        Future { [self] promise in
            load { promise(.success(())) }
        }
    }

    private func load(completion: @escaping () -> Void) {
        conversationStore.refresh(force: true) { [weak self, env] answer in
            // The number is asked for after the change too.
            if self?.tellThatItIsRead(answer) != true { UnreadMessageCount.shared.ask(env: env) }
            completion()
        }
    }

    /// The only place where an opened talk becomes read, besides the tap on an unread row of the list. If that one is on its way, or has arrived
    /// since the question, nothing goes out here. Without a network there is no answer, and the talk becomes read with the first one that comes.
    /// - returns: True if the server hears it now.
    private func tellThatItIsRead(_ answer: APIConversation?) -> Bool {
        guard let answer, answer.workflow_state == .unread, let question = answer.question, session == env.currentSession,
              ConversationNews.shared.mustTellThatItIsRead(conversationID, after: question)
        else { return false }
        changeState(of: conversationID, from: .unread, to: .read) { _, _ in }
        return true
    }

    public func updateStarred(starred: Bool) -> Future<URLResponse?, Error> {
        return StarConversation(id: conversationID, starred: starred).fetchWithFuture(environment: env)
    }

    public func updateState(messageId: String, state: ConversationWorkflowState) -> Future<URLResponse?, Error> {
        Future { [self] promise in
            changeState(of: messageId, from: conversation.value.first?.workflowState, to: state) { response, error in
                if let error {
                    promise(.failure(error))
                } else {
                    promise(.success(response))
                }
            }
        }
    }

    private func changeState(
        of conversationID: String,
        from oldState: ConversationWorkflowState?,
        to state: ConversationWorkflowState,
        completion: @escaping (URLResponse?, Error?) -> Void
    ) {
        if let oldState { TabBarMessageCountUpdater().updateBadgeCount(oldState: oldState, newState: state) }
        let didArrive = UnreadMessageCount.shared.changeWillGoOut(env: env)
        let stateDidArrive = ConversationNews.shared.stateWillChange(to: state, in: conversationID, of: env.currentSession)
        UpdateConversationState(id: conversationID, state: state).fetch(environment: env) { _, response, error in
            stateDidArrive(error == nil)
            didArrive()
            completion(response, error)
        }
    }

    public func deleteConversation(conversationId: String) -> Future<URLResponse?, Error> {
        return DeleteConversation(id: conversationId).fetchWithFuture(environment: env)
    }

    public func deleteConversationMessage(conversationId: String, messageId: String) -> Future<URLResponse?, Error> {
        return DeleteConversationMessage(id: conversationId, removeIds: [messageId]).fetchWithFuture(environment: env)
    }
}
