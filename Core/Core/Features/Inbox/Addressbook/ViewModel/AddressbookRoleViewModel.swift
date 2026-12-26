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

import Foundation
import Combine
import CombineExt
import UIKit

class AddressbookRoleViewModel: ObservableObject {
    // MARK: - Outputs
    @Published public private(set) var state: StoreState = .loading
    @Published private(set) var isNotUpdated = false
    @Published public private(set) var recipients: [Recipient] = []
    @Published public private(set) var selectedRecipients: [Recipient] = []
    @Published public private(set) var roles: [String] = []
    @Published public private(set) var roleRecipients: [String: [Recipient]] = [:]
    @Published public private(set) var canSelectAllRecipient = false
    /// Those that fit to the search.
    @Published private(set) var groups: [Recipient] = []

    public var isRolesViewVisible: Bool {
        searchText.value.isEmpty && !roles.isEmpty && !teachersOnly
    }

    public var isAllRecipientButtonVisible: Bool {
        searchText.value.isEmpty && canSelectAllRecipient && !allRecipient.ids.isEmpty
    }

    public var allRecipient: Recipient {
        // Canvas names the person who writes among the people of the course.
        Recipient(ids: recipients.flatMap { $0.ids }.filter { $0 != env.currentSession?.userID }, name: String(localized: "All in \(recipientContext.name)", bundle: .core), avatarURL: nil)
    }

    public var listCount: Int {
        if isRolesViewVisible {
            roles.count + (isAllRecipientButtonVisible ? 1 : 0) + groups.count
        } else {
            recipients.count + groups.count
        }
    }

    func countText(of group: Recipient) -> String {
        group.ids.count == 1
            ? String(localized: "1 student", bundle: .core)
            : String(localized: "\(group.ids.count) students", bundle: .core)
    }

    public let title = String(localized: "Select Recipients", bundle: .core)
    public let recipientContext: RecipientContext

    // MARK: - Inputs
    public let didTapRole = PassthroughSubject<(roleName: String, recipients: [Recipient], controller: WeakViewController), Never>()
    public let didTapRecipient = PassthroughSubject<Recipient, Never>()
    public let didTapDone = PassthroughRelay<WeakViewController>()

    // MARK: - Input / Output
    @Published public var searchText = CurrentValueSubject<String, Never>("")

    // MARK: - Private
    private var subscriptions = Set<AnyCancellable>()
    private let interactor: AddressbookInteractor
    private let router: Router
    private var env: AppEnvironment
    private let teachersOnly: Bool

    public init(
        env: AppEnvironment,
        router: Router,
        recipientContext: RecipientContext,
        teacherOnly: Bool = false,
        interactor: AddressbookInteractor,
        didSelectRecipient: PassthroughRelay<Recipient>,
        selectedRecipients: CurrentValueSubject<[Recipient], Never>
    ) {
        self.interactor = interactor
        self.recipientContext = recipientContext
        self.router = router
        self.env = env
        self.teachersOnly = teacherOnly

        setupOutputBindings(selectedRecipients: selectedRecipients)
        setupInputBindings(recipientDidSelect: didSelectRecipient, selectedRecipients: selectedRecipients)
    }

    /// What the page says in the state `error`.
    var loadFailure: LoadFailure { LoadFailure(interactor.error) }

    public func refresh() async {
        return await withCheckedContinuation { continuation in
            interactor.refresh().sink(
                receiveCompletion: {_ in
                    continuation.resume()
                }, receiveValue: { _ in }
            )
            .store(in: &subscriptions)
        }
    }

    private func setupOutputBindings(selectedRecipients: CurrentValueSubject<[Recipient], Never>) {
        interactor.state
            .assign(to: &$state)
        interactor.isNotUpdated
            .assign(to: &$isNotUpdated)
        interactor.recipients
            .map { searchRecipients in
                searchRecipients.map { Recipient(searchRecipient: $0) }
            }
            .combineLatest(searchText, interactor.groups)
            .map { (recipients, searchText, groups) in

                let foundResults = recipients.filter { recipient in
                    if searchText.isEmpty {
                        true
                    } else {
                        recipient.displayName.lowercased().contains(searchText.lowercased())
                    }
                }

                if searchText.isNotEmpty {
                    let format = String(localized: "d_results_found", bundle: .core)
                    let message = String.localizedStringWithFormat(format, foundResults.count + Self.filter(groups, by: searchText).count)
                    UIAccessibility.announce(message)
                }

                return foundResults
            }
            .assign(to: &$recipients)

        interactor.groups
            .combineLatest(searchText)
            .map { groups, searchText in Self.filter(groups, by: searchText) }
            .assign(to: &$groups)

        interactor.recipients
            .map { recipients -> [String: [Recipient]] in
                var recipientsByRole: [String: [Recipient]] = [:]

                for recipient in recipients {
                    for role in recipient.roleNames {
                        var recipientsForRole = recipientsByRole[role] ?? []
                        recipientsForRole.append(Recipient(searchRecipient: recipient))
                        recipientsByRole[role] = recipientsForRole
                    }
                }

                return recipientsByRole
            }
            .sink { [weak self] recipientsByRoles in
                self?.roles = Array(recipientsByRoles.keys).sorted()
                self?.roleRecipients = recipientsByRoles
            }
            .store(in: &subscriptions)

        interactor.canSelectAllRecipient
            .assign(to: &$canSelectAllRecipient)

        selectedRecipients
            .assign(to: &$selectedRecipients)
    }

    private static func filter(_ groups: [Recipient], by searchText: String) -> [Recipient] {
        searchText.isEmpty ? groups : groups.filter { $0.displayName.lowercased().contains(searchText.lowercased()) }
    }

    private func setupInputBindings(recipientDidSelect: PassthroughRelay<Recipient>, selectedRecipients: CurrentValueSubject<[Recipient], Never>) {
        didTapDone
            .sink { [router] viewController in
                router.dismiss(viewController)
            }
            .store(in: &subscriptions)

        didTapRole
            .sink { [weak self] (roleName, recipients, viewController) in
                if let self {
                    self.router.show(
                        AddressBookAssembly.makeAddressbookRecipientViewController(
                            recipientContext: self.recipientContext,
                            roleName: roleName,
                            recipients: recipients,
                            canSelectAllRecipient: self.canSelectAllRecipient,
                            recipientDidSelect: recipientDidSelect,
                            selectedRecipients: selectedRecipients,
                            env: env
                        ),
                        from: viewController
                    )
                }
            }
            .store(in: &subscriptions)

        didTapRecipient
            .sink { recipient in
                recipientDidSelect.accept(recipient)
            }
            .store(in: &subscriptions)
    }
}

private extension SearchRecipient {

    var roleNames: Set<String> {
        Set(commonCourses.map { AddressbookRole(enrollmentType: $0.role).name })
    }
}
