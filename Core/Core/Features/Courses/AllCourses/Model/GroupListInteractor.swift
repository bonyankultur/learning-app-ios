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

public protocol GroupListInteractor {
    // MARK: - Outputs

    func getGroups() -> AnyPublisher<[AllCoursesGroupItem], Error>
    /// Why the last update failed. The saved groups stay all the same.
    var error: AnyPublisher<Error?, Never> { get }

    // MARK: - Inputs

    func loadAsync()
    func refresh() -> AnyPublisher<Void, Never>
    func setFilter(_ filter: String) -> AnyPublisher<Void, Never>
}

public extension GroupListInteractor {
    var error: AnyPublisher<Error?, Never> { Just<Error?>(nil).eraseToAnyPublisher() }
}

public class GroupListInteractorLive: GroupListInteractor {
    // MARK: - Dependencies
    private var shouldListGroups: Bool
    private var app: AppEnvironment.App?

    // MARK: - Private properties

    private let groupListStore: ReactiveStore<GetAllCoursesGroupListUseCase>
    private let savedGroups: SavedDataStore<GetAllCoursesGroupListUseCase>
    private let searchQuery = CurrentValueSubject<String, Error>("")
    private var subscriptions = Set<AnyCancellable>()

    // MARK: - Init

    public init(shouldListGroups: Bool) {
        self.shouldListGroups = shouldListGroups

        groupListStore = ReactiveStore(
            useCase: GetAllCoursesGroupListUseCase()
        )
        savedGroups = SavedDataStore(groupListStore)
    }

    // MARK: - Outputs

    public func getGroups() -> AnyPublisher<[AllCoursesGroupItem], Error> {
        guard shouldListGroups else {
            return Just([])
                .setFailureType(to: Error.self)
                .eraseToAnyPublisher()
        }
        return savedGroups
            .entities()
            .setFailureType(to: Error.self)
            .filter(with: searchQuery)
            .map { groups in
                groups
                    .filter { $0.isAccessible && !$0.concluded }
                    .map { AllCoursesGroupItem(from: $0) }
            }
            .eraseToAnyPublisher()
    }

    public var error: AnyPublisher<Error?, Never> { savedGroups.error }

    // MARK: - Inputs

    public func loadAsync() {
        guard shouldListGroups else {
            return
        }
        groupListStore
            .getEntities()
            .sink()
            .store(in: &subscriptions)
    }

    public func refresh() -> AnyPublisher<Void, Never> {
        guard shouldListGroups else {
            return Just(()).eraseToAnyPublisher()
        }
        return savedGroups.refresh()
    }

    public func setFilter(_ filter: String) -> AnyPublisher<Void, Never> {
        guard shouldListGroups else {
            return Just(()).eraseToAnyPublisher()
        }
        searchQuery.send(filter)
        return Just(()).eraseToAnyPublisher()
    }
}
