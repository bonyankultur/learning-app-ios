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

class AddressbookInteractorLive: AddressbookInteractor {
    // MARK: - Outputs

    public var state = CurrentValueSubject<StoreState, Never>(.loading)
    public var recipients = CurrentValueSubject<[SearchRecipient], Never>([])
    public var canSelectAllRecipient = CurrentValueSubject<Bool, Never>(false)
    let groups = CurrentValueSubject<[Recipient], Never>([])
    var error: Error? { recipientStore.error ?? permissionStore.error }
    var isNotUpdated: AnyPublisher<Bool, Never> {
        recipientStore.notUpdatedPublisher
            .combineLatest(permissionStore.notUpdatedPublisher) { $0 || $1 }
            .eraseToAnyPublisher()
    }

    // MARK: - Private

    private var subscriptions = Set<AnyCancellable>()
    private let recipientStore: Store<GetSearchRecipients>
    private let permissionStore: Store<GetContextPermissions>
    private let context: Context
    private let groupInteractor: GroupReceiversInteractor?

    /// - parameters:
    ///   - groupInteractor: Nil if the person cannot choose a group here.
    init(
        env: AppEnvironment,
        recipientContext: RecipientContext,
        teacherOnly: Bool = false,
        groupInteractor: GroupReceiversInteractor? = nil
    ) {
        self.context = recipientContext.context
        self.groupInteractor = groupInteractor
        self.recipientStore = env.subscribe(
            GetSearchRecipients(context: recipientContext.context, qualifier: teacherOnly ? .teachers : nil)
        )
        self.permissionStore = env.subscribe(GetContextPermissions(context: recipientContext.context, permissions: [.sendMessagesAll]))

        StoreState.combineLatest(
            recipientStore.statePublisher,
            permissionStore.statePublisher
        )
        .subscribe(state)
        .store(in: &subscriptions)

        recipientStore
            .allObjects
            .subscribe(recipients)
            .store(in: &subscriptions)

        permissionStore
            .allObjects
            .compactMap { $0.first }
            .map { $0.sendMessagesAll }
            .subscribe(canSelectAllRecipient)
            .store(in: &subscriptions)

        recipientStore.exhaust()
        permissionStore.exhaust()
        loadGroups()
    }

    private func loadGroups() {
        groupInteractor?
            .groups(in: context)
            .sink { [groups] in groups.send($0) }
            .store(in: &subscriptions)
    }

    public func refresh() -> Future<Void, Never> {
        loadGroups()
        // The page waits for both, so a failed one must be asked again.
        if permissionStore.error != nil { permissionStore.refresh(force: true) }
        return recipientStore.refreshWithFuture(force: true)
    }
}
