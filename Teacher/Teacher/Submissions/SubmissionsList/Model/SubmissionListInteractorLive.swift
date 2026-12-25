//
// This file is part of Canvas.
// Copyright (C) 2025-present  Instructure, Inc.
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

import Core
import Combine

class SubmissionListInteractorLive: SubmissionListInteractor {

    let context: Context
    let assignmentID: String

    private let env: AppEnvironment
    private var subscriptions = Set<AnyCancellable>()
    private var submissionsSubscription: AnyCancellable?

    private var customStatusesStore: ReactiveStore<GetCustomGradeStatuses>
    private var courseStore: ReactiveStore<GetCourse>
    private var courseSectionsStore: ReactiveStore<GetCourseSections>
    private var enrollmentsStore: ReactiveStore<GetEnrollments>

    private var assignmentStore: ReactiveStore<GetAssignment>
    private var submissionsStore: ReactiveStore<GetSubmissions>?
    private var userGroupsStore: ReactiveStore<GetUserGroups>

    private(set) var didFailToLoadSubmissions = false
    private var submissionsSubject = PassthroughSubject<[Submission], Never>()
    private var differentiationTagsSubject: CurrentValueSubject<[CDUserGroup], Never>
    private var preferencesSubject: CurrentValueSubject<SubmissionListPreferences, Never>

    init(context: Context, assignmentID: String, filter: GetSubmissions.Filter?, env: AppEnvironment) {
        self.context = context
        self.assignmentID = assignmentID
        self.preferencesSubject = CurrentValueSubject<SubmissionListPreferences, Never>(
            SubmissionListPreferences(filter: filter, sortMode: .studentSortableName)
        )
        self.differentiationTagsSubject = CurrentValueSubject<[CDUserGroup], Never>([])
        self.env = env

        customStatusesStore = ReactiveStore(
            useCase: GetCustomGradeStatuses(courseID: context.id),
            environment: env
        )

        courseStore = ReactiveStore(
            useCase: GetCourse(courseID: context.id),
            environment: env
        )

        courseSectionsStore = ReactiveStore(
            useCase: GetCourseSections(courseID: context.id),
            environment: env
        )

        enrollmentsStore = ReactiveStore(
            useCase: GetEnrollments(context: context),
            environment: env
        )

        assignmentStore = ReactiveStore(
            useCase: GetAssignment(courseID: context.id, assignmentID: assignmentID),
            environment: env
        )

        userGroupsStore = ReactiveStore(
            useCase: GetUserGroups(courseId: context.id, filterToDifferentiationTags: true),
            environment: env
        )

        preferencesSubject
            .sink { [weak self] pref in
                self?.setupSubmissionsStore(pref)
            }
            .store(in: &subscriptions)

        /// Light loading for custom statuses
        customStatusesStore
            .getEntities()
            .sink()
            .store(in: &subscriptions)

        /// Load differentiation tags
        userGroupsStore
            .observeEntitiesAlsoAfterError()
            .sink { [weak differentiationTagsSubject] in
                differentiationTagsSubject?.send($0)
            }
            .store(in: &subscriptions)
    }

    private func setupSubmissionsStore(_ pref: SubmissionListPreferences) {
        let store = ReactiveStore(
            useCase: GetSubmissions(
                context: context,
                assignmentID: assignmentID,
                filter: pref.filter,
                sortMode: pref.sortMode
            ),
            environment: env
        )

        submissionsStore = store
        submissionsSubscription?.cancel()
        submissionsSubscription = store
            .getEntities(ignoreCache: true, keepObservingDatabaseChanges: true)
            .map { (list: $0, didFail: false) }
            .catch { _ in
                store
                    .getEntitiesFromDatabase(keepObservingDatabaseChanges: true)
                    .replaceError(with: [])
                    .map { (list: $0, didFail: true) }
            }
            .sink { [weak self] result in
                self?.didFailToLoadSubmissions = result.didFail
                self?.submissionsSubject.send(result.list.filterOutStudentViewUsers())
            }
    }

    var assignment: AnyPublisher<Assignment?, Never> {
        assignmentStore
            .observeEntitiesAlsoAfterError()
            .map { $0.first }
            .eraseToAnyPublisher()
    }

    var course: AnyPublisher<Course?, Never> {
        let course = courseStore
            .observeEntitiesAlsoAfterError()
            .map { $0.first }

        let enrollments = enrollmentsStore
            .getEntities()
            .mapToVoid()
            .replaceError(with: ())

        return Publishers
            .CombineLatest(course, enrollments)
            .map { $0.0 }
            .eraseToAnyPublisher()
    }

    var courseSections: AnyPublisher<[CourseSection], Never> {
        courseSectionsStore
            .observeEntitiesAlsoAfterError()
    }

    var submissions: AnyPublisher<[Submission], Never> {
        submissionsSubject.eraseToAnyPublisher()
    }

    var assigneeGroups: AnyPublisher<[AssigneeGroup], Never> {
        assignment
            .flatMap { [weak self] assignment in
                guard let self, let categoryID = assignment?.groupCategoryID else {
                    return Just([AssigneeGroup]()).eraseToAnyPublisher()
                }

                return ReactiveStore(
                    useCase: GetGroupsInCategory(categoryID),
                    environment: self.env
                )
                .getEntities(ignoreCache: true)
                .flatMap({ groups in
                    Publishers
                        .Sequence(sequence: groups)
                        .flatMap { [weak self] group in
                            guard let self else {
                                return Just(AssigneeGroup(group: group))
                                    .eraseToAnyPublisher()
                            }

                            return self
                                .env
                                .api
                                .makeRequest(GetGroupUsersRequest(groupID: group.id))
                                .map { (users: [APIUser], _) in
                                    let userIDs = users.map { $0.id.value }
                                    return AssigneeGroup(group: group, memberIDs: userIDs)
                                }
                                .replaceError(with: AssigneeGroup(group: group))
                                .eraseToAnyPublisher()
                        }
                        .collect()
                })
                .replaceError(with: [])
                .eraseToAnyPublisher()
            }
            .eraseToAnyPublisher()
    }

    var differentiationTags: AnyPublisher<[CDUserGroup], Never> {
        differentiationTagsSubject.eraseToAnyPublisher()
    }

    func refresh() -> AnyPublisher<Void, Never> {
        if didFailToLoadSubmissions {
            // After a failure the list only follows the saved data, and that does not change if nobody has handed in.
            setupSubmissionsStore(preferencesSubject.value)
        }
        return Publishers.CombineLatest(
            Publishers.CombineLatest3(
                customStatusesStore.forceRefresh(),
                courseStore.forceRefresh(),
                courseSectionsStore.forceRefresh(),
            )
            .mapToVoid(),
            Publishers.CombineLatest4(
                enrollmentsStore.forceRefresh(),
                assignmentStore.forceRefresh(),
                userGroupsStore.forceRefresh(),
                submissionsStore?.forceRefresh() ?? Just<Void>(()).eraseToAnyPublisher()
            )
            .mapToVoid()
        )
        .mapToVoid()
        .eraseToAnyPublisher()
    }

    func applyPreferences(_ pref: SubmissionListPreferences) {
        preferencesSubject.send(pref)
    }
}

private extension ReactiveStore {

    /// A failed load ends the normal stream, and the page would then not see the result of a refresh. This one goes on with the saved data.
    func observeEntitiesAlsoAfterError() -> AnyPublisher<[U.Model], Never> {
        getEntities(keepObservingDatabaseChanges: true)
            .catch { [self] _ in getEntitiesFromDatabase(keepObservingDatabaseChanges: true) }
            .replaceError(with: [])
            .eraseToAnyPublisher()
    }
}

private extension [Submission] {

    func filterOutStudentViewUsers() -> [Submission] {
        var filteredSubmissions = self
        filteredSubmissions.removeAll { submission in
            submission.enrollments.contains { enrollment in
                enrollment.isStudentView
            }
        }
        return filteredSubmissions
    }
}
