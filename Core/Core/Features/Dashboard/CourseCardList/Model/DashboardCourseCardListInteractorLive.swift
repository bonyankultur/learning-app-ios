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

public protocol DashboardCourseCardListInteractor {
    // MARK: - Outputs

    var state: CurrentValueSubject<StoreState, Never> { get }
    /// Why the state is `error`, if it is known.
    var error: Error? { get }
    /// The last update failed, and the page shows what is saved.
    var isNotUpdated: AnyPublisher<Bool, Never> { get }
    var courseCardList: CurrentValueSubject<[DashboardCard], Never> { get }

    // MARK: - Inputs

    func refresh() -> Future<Void, Never>

    // MARK: - Init

    init(env: AppEnvironment, showOnlyTeacherEnrollment: Bool)
}

public extension DashboardCourseCardListInteractor {
    var error: Error? { nil }
    var isNotUpdated: AnyPublisher<Bool, Never> { Just(false).eraseToAnyPublisher() }
}

public class DashboardCourseCardListInteractorLive: DashboardCourseCardListInteractor {
    // MARK: - Outputs

    public let state = CurrentValueSubject<StoreState, Never>(.loading)
    public let courseCardList: CurrentValueSubject<[DashboardCard], Never> = .init([])
    public var error: Error? { courseCardListStore.error ?? courseListStore.error }
    public var isNotUpdated: AnyPublisher<Bool, Never> {
        courseCardListStore.notUpdatedPublisher
            .combineLatest(courseListStore.notUpdatedPublisher) { $0 || $1 }
            .eraseToAnyPublisher()
    }

    // MARK: - Private State

    private let courseCardListStore: Store<GetDashboardCards>
    private let courseListStore: Store<GetDashboardCourses>
    private var subscriptions = Set<AnyCancellable>()

    public required init(env: AppEnvironment = .shared, showOnlyTeacherEnrollment: Bool) {
        courseCardListStore = env.subscribe(GetDashboardCards(showOnlyTeacherEnrollment: showOnlyTeacherEnrollment))
        courseListStore = env.subscribe(GetDashboardCourses())

        Publishers.CombineLatest(
            courseCardListStore.allObjects,
            courseListStore.allObjects
        )
        .map { $0.0 }
        .subscribe(courseCardList)
        .store(in: &subscriptions)

        StoreState.combineLatest(
            courseCardListStore.statePublisher,
            courseListStore.statePublisher
        )
        .eraseToAnyPublisher()
        // Publish empty state if there are no course cards in the list. The cards can answer after the courses, and then the state of both
        // together does not change any more. So the state of the cards must come from its own publisher.
        .combineLatest(courseCardListStore.statePublisher) { combinedState, cardsState in
            combinedState == .error || combinedState == .loading ? combinedState : cardsState
        }
        // The cards speak through both publishers, so the old state comes a second time before the new one.
        .removeDuplicates()
        .subscribe(state)
        .store(in: &subscriptions)

        courseCardListStore.exhaust()
        courseListStore.exhaust()
    }

    // MARK: - Inputs

    public func refresh() -> Future<Void, Never> {
        Future { [weak self] promise in
            guard let self else {
                return promise(.success(()))
            }
            Publishers
                .CombineLatest4(
                    self.courseCardListStore.refreshWithFuture(force: true),
                    self.courseCardListStore.exhaustWithFuture(),
                    self.courseListStore.refreshWithFuture(force: true),
                    self.courseListStore.exhaustWithFuture()
                )
                .sink { _ in
                    promise(.success(()))
                }
                .store(in: &self.subscriptions)
        }
    }
}
