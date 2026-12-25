//
// This file is part of Canvas.
// Copyright (C) 2024-present  Instructure, Inc.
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
import Foundation

public struct GradeListGradingPeriodData {
    let course: Course
    let currentlyActiveGradingPeriodID: String?
    let gradingPeriods: [GradingPeriod]
}

public protocol GradeListInteractor {
    var courseID: String { get }

    func getGrades(
        arrangeBy: GradeArrangementOptions,
        baseOnGradedAssignment: Bool,
        gradingPeriodID: String?,
        ignoreCache: Bool
    ) -> AnyPublisher<GradeListData, Error>

    func loadBaseData(
        ignoreCache: Bool
    ) -> AnyPublisher<GradeListGradingPeriodData, Error>

    /// The saved grades of the current grading period, to show until the server answers. Nil if there was no answer before.
    func savedGrades(
        arrangeBy: GradeArrangementOptions,
        baseOnGradedAssignment: Bool
    ) -> GradeListData?

    func isWhatIfScoreFlagEnabled() -> Bool
}

extension GradeListInteractor {
    public func savedGrades(arrangeBy _: GradeArrangementOptions, baseOnGradedAssignment _: Bool) -> GradeListData? { nil }
}

public final class GradeListInteractorLive: GradeListInteractor {

    // MARK: - Dependencies

    public let courseID: String
    private let userID: String?
    private let filterAssignmentsToUserID: Bool
    private let env: AppEnvironment

    // MARK: - Private properties
    private let customStatusesStore: ReactiveStore<GetCustomGradeStatuses>
    private let colorListStore: ReactiveStore<GetCustomColors>
    private let courseStore: ReactiveStore<GetCourse>
    private let gradingPeriodListStore: ReactiveStore<GetGradingPeriods>

    // MARK: - Init

    /// - parameters:
    ///   - filterAssignmentsToUserID: If true, the assignments will be filtered to the userID. This is used for parent accounts where the assignments API call returns all students' assignments.
    public init(
        env: AppEnvironment,
        courseID: String,
        userID: String?,
        filterAssignmentsToUserID: Bool? = nil
    ) {
        self.env = env
        self.courseID = courseID
        self.userID = userID
        self.filterAssignmentsToUserID = filterAssignmentsToUserID ?? (env.app == .parent)

        customStatusesStore = ReactiveStore(
            useCase: GetCustomGradeStatuses(courseID: courseID),
            environment: env
        )

        colorListStore = ReactiveStore(
            useCase: GetCustomColors(),
            environment: env
        )

        courseStore = ReactiveStore(
            useCase: GetCourse(courseID: courseID),
            environment: env
        )

        gradingPeriodListStore = ReactiveStore(
            useCase: GetGradingPeriods(courseID: courseID),
            environment: env
        )
    }

    public func loadBaseData(ignoreCache: Bool) -> AnyPublisher<GradeListGradingPeriodData, Error> {
        let userID = userID
        return Publishers.Zip4(
            customStatusesStore.getEntities(
                ignoreCache: ignoreCache
            )
            .replaceError(with: [])
            .setFailureType(to: Error.self),
            colorListStore.getEntities(
                ignoreCache: ignoreCache
            ),
            courseStore.getEntities(
                ignoreCache: ignoreCache
            ).compactMap { $0.first },
            gradingPeriodListStore.getEntities(
                ignoreCache: ignoreCache,
                loadAllPages: true
            )
        )
        .map { (_, _, course, gradingPeriods) in
            let courseEnrollment = course.enrollmentForGrades(userId: userID, includingCompleted: true)
            return GradeListGradingPeriodData(
                course: course,
                currentlyActiveGradingPeriodID: courseEnrollment?.currentGradingPeriodID,
                gradingPeriods: gradingPeriods
            )
        }
        .eraseToAnyPublisher()
    }

    public func getGrades(
        arrangeBy: GradeArrangementOptions,
        baseOnGradedAssignment: Bool,
        gradingPeriodID: String?,
        ignoreCache: Bool
    ) -> AnyPublisher<GradeListData, Error> {
        let enrollmentListStore = makeEnrollmentListStore(gradingPeriodID: gradingPeriodID)
        let assignmentListStore = makeAssignmentListStore(gradingPeriodID: gradingPeriodID)

        return Publishers.Zip3(
            loadCachedCoursesAndGradingPeriods(),
            assignmentListStore.getEntities(
                ignoreCache: ignoreCache,
                loadAllPages: true
            ),
            enrollmentListStore.getEntities(
                ignoreCache: true,
                loadAllPages: true
            )
        )
        .compactMap { [weak self] (courseAndGradingPeriods, assignments, enrollments) -> GradeListData? in
            self?.makeListData(
                course: courseAndGradingPeriods.0,
                gradingPeriods: courseAndGradingPeriods.1,
                assignments: assignments,
                enrollments: enrollments,
                arrangeBy: arrangeBy,
                baseOnGradedAssignment: baseOnGradedAssignment,
                gradingPeriodID: gradingPeriodID
            )
        }
        .eraseToAnyPublisher()
    }

    public func savedGrades(
        arrangeBy: GradeArrangementOptions,
        baseOnGradedAssignment: Bool
    ) -> GradeListData? {
        guard let course = courseStore.useCase.fetchFromDatabase(environment: env).first else { return nil }

        let gradingPeriodID = course.enrollmentForGrades(userId: userID, includingCompleted: true)?.currentGradingPeriodID
        let assignments = makeAssignmentListStore(gradingPeriodID: gradingPeriodID).useCase
        let enrollments = makeEnrollmentListStore(gradingPeriodID: gradingPeriodID).useCase

        // Other pages save some of the same data, but without the answers for this page it is not complete and the total can be wrong.
        let context = env.database.viewContext
        guard assignments.lastAnswer(in: context) != nil, enrollments.lastAnswer(in: context) != nil else { return nil }

        return makeListData(
            course: course,
            gradingPeriods: gradingPeriodListStore.useCase.fetchFromDatabase(environment: env),
            assignments: assignments.fetchFromDatabase(environment: env),
            enrollments: enrollments.fetchFromDatabase(environment: env),
            arrangeBy: arrangeBy,
            baseOnGradedAssignment: baseOnGradedAssignment,
            gradingPeriodID: gradingPeriodID
        )
    }

    public func isWhatIfScoreFlagEnabled() -> Bool {
        ExperimentalFeature.whatIfScore.isEnabled && AppEnvironment.shared.app == .student
    }

    // MARK: - Private Methods

    private func makeEnrollmentListStore(gradingPeriodID: String?) -> ReactiveStore<GetEnrollments> {
        ReactiveStore(
            useCase: GetEnrollments(
                context: .course(courseID),
                userID: userID,
                gradingPeriodID: gradingPeriodID,
                types: ["StudentEnrollment", "StudentViewEnrollment"],
                states: [.active, .completed]
            ),
            environment: env
        )
    }

    private func makeAssignmentListStore(gradingPeriodID: String?) -> ReactiveStore<GetAssignmentsByGroup> {
        ReactiveStore(
            useCase: GetAssignmentsByGroup(
                courseID: courseID,
                gradingPeriodID: gradingPeriodID,
                gradedOnly: true,
                userID: filterAssignmentsToUserID ? userID : nil
            ),
            environment: env
        )
    }

    private func makeListData(
        course: Course,
        gradingPeriods: [GradingPeriod],
        assignments: [Assignment],
        enrollments: [Enrollment],
        arrangeBy: GradeArrangementOptions,
        baseOnGradedAssignment: Bool,
        gradingPeriodID: String?
    ) -> GradeListData {
        let courseEnrollment = course.enrollmentForGrades(userId: userID, includingCompleted: true)

        let assignmentSections: [AssignmentListSection]
        switch arrangeBy {
        case .dueDate:
            assignmentSections = groupAssignmentsByDueDate(assignments)
        case .groupName:
            assignmentSections = groupAssignmentsByAssignmentGroups(assignments)
        }

        return GradeListData(
            id: UUID.string,
            userID: userID ?? "",
            courseName: course.nameWithClass,
            courseColor: course.color,
            assignmentSections: assignmentSections,
            isGradingPeriodHidden: courseEnrollment?.multipleGradingPeriodsEnabled == false,
            gradingPeriods: gradingPeriods,
            currentGradingPeriod: getGradingPeriod(id: gradingPeriodID, gradingPeriods: gradingPeriods),
            totalGradeText: calculateTotalGrade(
                course: course,
                enrollments: enrollments,
                gradingPeriodID: gradingPeriodID,
                baseOnGradedAssignments: baseOnGradedAssignment
            ),
            currentGradingPeriodID: courseEnrollment?.currentGradingPeriodID
        )
    }

    private func loadCachedCoursesAndGradingPeriods() -> AnyPublisher<(Course, [GradingPeriod]), Error> {
        Publishers.Zip(
            courseStore.getEntities(
                ignoreCache: false
            ).compactMap { $0.first },
            gradingPeriodListStore.getEntities(
                ignoreCache: false,
                loadAllPages: true
            )
        )
        .eraseToAnyPublisher()
    }

    private func getGradingPeriod(id: String?, gradingPeriods: [GradingPeriod]) -> GradingPeriod? {
        guard let id else {
            return nil
        }
        return gradingPeriods.filter { $0.id == id }.first
    }

    private func groupAssignmentsByAssignmentGroups(_ assignments: [Assignment]) -> [AssignmentListSection] {
        let allAssignments = assignments
            .sorted {
                switch ($0.assignmentGroupPosition, $1.assignmentGroupPosition) {
                case let (lhsPosition, rhsPosition) where lhsPosition < rhsPosition:
                    true
                case let (lhsPosition, rhsPosition) where lhsPosition == rhsPosition:
                    $0.dueAtForSorting < $1.dueAtForSorting
                default:
                    false
                }
            }

        var assignmentsByGroup: [String: [Assignment]] = [:]
        var groupIds: [String] = []
        allAssignments.forEach { assignment in
            let groupId = assignment.assignmentGroupID ?? ""
            if assignmentsByGroup.keys.contains(groupId) {
                assignmentsByGroup[groupId]?.append(assignment)
            } else {
                assignmentsByGroup[groupId] = [assignment]
                groupIds.append(groupId)
            }
        }

        return groupIds.compactMap { groupId in
            guard let assignments = assignmentsByGroup[groupId] else { return nil }
            return AssignmentListSection(
                id: groupId,
                title: assignments.first?.assignmentGroup?.name ?? "",
                rows: assignments.map { row(for: $0) }
            )
        }
    }

    private func groupAssignmentsByDueDate(_ assignments: [Assignment]) -> [AssignmentListSection] {
        let allAssignments = assignments
            .sorted {
                $0.dueAtForSorting < $1.dueAtForSorting
            }

        var overdueAssignments: [Assignment] = []
        var upcomingAssignments: [Assignment] = []
        var pastAssignments: [Assignment] = []
        let now = Clock.now
        allAssignments.forEach { assignment in
            let dueAt = assignment.dueAtForSorting
            if let lockAt = assignment.lockAt {
                if lockAt >= now, dueAt <= now {
                    overdueAssignments.append(assignment)
                } else if lockAt > now, dueAt > now {
                    upcomingAssignments.append(assignment)
                } else {
                    pastAssignments.append(assignment)
                }
            } else if dueAt <= now {
                overdueAssignments.append(assignment)
            } else if dueAt > now {
                upcomingAssignments.append(assignment)
            }
        }

        var sections: [AssignmentListSection] = []
        if overdueAssignments.isNotEmpty {
            sections.append(.init(
                id: "overdueAssignments",
                title: String(localized: "Overdue Assignments", bundle: .core),
                rows: overdueAssignments.map { row(for: $0) }
            ))
        }
        if upcomingAssignments.isNotEmpty {
            sections.append(.init(
                id: "upcomingAssignments",
                title: String(localized: "Upcoming Assignments", bundle: .core),
                rows: upcomingAssignments.map { row(for: $0) }
            ))
        }
        if pastAssignments.isNotEmpty {
            sections.append(.init(
                id: "pastAssignments",
                title: String(localized: "Past Assignments", bundle: .core),
                rows: pastAssignments.map { row(for: $0) }
            ))
        }

        return sections
    }

    private func row(for assignment: Assignment) -> AssignmentListSection.Row {
        .gradeListRow(.init(assignment: assignment, userId: userID))
    }

    private func calculateTotalGrade(
        course: Course,
        enrollments: [Enrollment],
        gradingPeriodID: String?,
        baseOnGradedAssignments: Bool
    ) -> String? {
        let courseEnrollment = course.enrollmentForGrades(userId: userID, includingCompleted: true)
        let gradeEnrollment = gradeEnrollment(from: enrollments)
        let hideQuantitativeData = course.hideQuantitativeData == true

        // When these conditions are met we don't show any grade, instead we display a lock icon.
        if (courseEnrollment?.multipleGradingPeriodsEnabled == true &&
            courseEnrollment?.totalsForAllGradingPeriodsOption == false &&
            gradingPeriodID == nil) || course.hideFinalGrades {
            return nil
        } else if hideQuantitativeData {
            return getGradeForHideQuantitativeData(
                baseOnGradedAssignments: baseOnGradedAssignments,
                courseEnrollment: courseEnrollment,
                gradeEnrollment: gradeEnrollment,
                gradingPeriodID: gradingPeriodID,
                course: course
            )
        } else {
            return getGradeForShowQuantitativeData(
                baseOnGradedAssignments: baseOnGradedAssignments,
                courseEnrollment: courseEnrollment,
                gradeEnrollment: gradeEnrollment,
                gradingPeriodID: gradingPeriodID,
                gradingScheme: course.gradingScheme
            )
        }
    }

    private func getGradeForHideQuantitativeData(
        baseOnGradedAssignments: Bool,
        courseEnrollment: Enrollment?,
        gradeEnrollment: Enrollment?,
        gradingPeriodID: String?,
        course: Course
    ) -> String? {
        if let gradingPeriodID {
            return getGradeForGradingPeriod(gradingPeriodID: gradingPeriodID)
        } else {
            return getGradeForNoGradingPeriod()
        }

        func getGradeForGradingPeriod(gradingPeriodID: String) -> String? {
            let letterGrade = baseOnGradedAssignments
                ? gradeEnrollment?.currentGrade(gradingPeriodID: gradingPeriodID)
                : gradeEnrollment?.finalGrade(gradingPeriodID: gradingPeriodID)

            if let letterGrade {
                return letterGrade
            } else {
                return gradeEnrollment?.convertedLetterGrade(
                    gradingPeriodID: gradingPeriodID,
                    gradingScheme: course.gradingScheme
                )
            }
        }

        func getGradeForNoGradingPeriod() -> String? {
            let letterGrade = (
                baseOnGradedAssignments
                ? courseEnrollment?.computedCurrentGrade
                : courseEnrollment?.computedFinalGrade
            ) ?? courseEnrollment?.computedCurrentLetterGrade

            if courseEnrollment?.multipleGradingPeriodsEnabled == true,
               courseEnrollment?.totalsForAllGradingPeriodsOption == false {
                return nil
            } else if let letterGrade {
                return letterGrade
            } else {
                return courseEnrollment?.convertedLetterGrade(
                    gradingPeriodID: nil,
                    gradingScheme: course.gradingScheme
                )
            }
        }
    }

    private func getGradeForShowQuantitativeData(
        baseOnGradedAssignments: Bool,
        courseEnrollment: Enrollment?,
        gradeEnrollment: Enrollment?,
        gradingPeriodID: String?,
        gradingScheme: GradingScheme
    ) -> String? {
        var letterGrade: String?
        var localGrade: String?
        if let gradingPeriodID {
            getGradeForGradingPeriod(gradingPeriodID: gradingPeriodID)
        } else {
            getGradeForNoGradingPeriod()
        }

        if let scoreText = localGrade, let letterGrade {
            return scoreText + " (\(letterGrade))"
        } else {
            return localGrade
        }

        func getGradeForGradingPeriod(gradingPeriodID: String) {
            if baseOnGradedAssignments {
                localGrade = gradeEnrollment?.formattedCurrentScore(gradingPeriodID: gradingPeriodID, gradingScheme: gradingScheme)
                letterGrade = gradeEnrollment?.currentGrade(gradingPeriodID: gradingPeriodID)
            } else {
                localGrade = gradeEnrollment?.formattedFinalScore(gradingPeriodID: gradingPeriodID, gradingScheme: gradingScheme)
                letterGrade = gradeEnrollment?.finalGrade(gradingPeriodID: gradingPeriodID)
            }
        }

        func getGradeForNoGradingPeriod() {
            if baseOnGradedAssignments {
                localGrade = gradeEnrollment?.formattedCurrentScore(gradingPeriodID: nil, gradingScheme: gradingScheme)
            } else {
                localGrade = gradeEnrollment?.formattedFinalScore(gradingPeriodID: nil, gradingScheme: gradingScheme)
            }
            if courseEnrollment?.multipleGradingPeriodsEnabled == true, courseEnrollment?.totalsForAllGradingPeriodsOption == false {
                letterGrade = nil
            } else {
                if baseOnGradedAssignments {
                    letterGrade = courseEnrollment?.computedCurrentGrade ?? courseEnrollment?.computedCurrentLetterGrade
                } else {
                    letterGrade = courseEnrollment?.computedFinalGrade ?? courseEnrollment?.computedCurrentLetterGrade
                }
            }
        }
    }

    private func courseEnrollment(_ course: Course, userId: String?) -> Enrollment? {
        course.enrollmentForGrades(userId: userId, includingCompleted: true)
    }

    private func gradeEnrollment(from list: [Enrollment]) -> Enrollment? {
        func first(of state: EnrollmentState) -> Enrollment? {
            return list.first(where: {
                $0.id != nil &&
                $0.state == state &&
                $0.userID == userID &&
                $0.type.lowercased().contains("student")
            })
        }
        return first(of: .active) ?? first(of: .completed)
    }
}
