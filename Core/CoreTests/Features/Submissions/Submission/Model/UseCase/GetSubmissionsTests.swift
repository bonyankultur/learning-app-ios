//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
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

import XCTest
@testable import Core
import TestsFoundation

class GetSubmissionsTests: CoreTestCase {
    func testItCreatesSubmission() {
        let context = Context(.course, id: "1")
        let apiSubmission = APISubmission.make(
            assignment_id: "2",
            user_id: "3"
        )

        let getSubmission = GetSubmission(context: context, assignmentID: "2", userID: "3")
        getSubmission.write(response: apiSubmission, urlResponse: nil, to: databaseClient)

        let submissions: [Submission] = databaseClient.fetch()
        XCTAssertEqual(submissions.count, 1)
        let submission = submissions.first!
        XCTAssertEqual(submission.assignmentID, "2")
        XCTAssertEqual(submission.userID, "3")
    }

    func testItCreatesSubmissionHistory() {
        let context = Context(.course, id: "1")
        let apiSubmission = APISubmission.make(
            assignment_id: "2",
            attempt: 2,
            submission_history: [
                APISubmission.make(assignment_id: "2", attempt: 2, user_id: "3"),
                APISubmission.make(assignment_id: "2", attempt: 1, user_id: "3")
            ],
            user_id: "3"
        )
        let getSubmission = GetSubmission(context: context, assignmentID: "2", userID: "3")
        getSubmission.write(response: apiSubmission, urlResponse: nil, to: databaseClient)

        let submissions: [Submission] = databaseClient.fetch()
        XCTAssertEqual(submissions.count, 2)
        let submission = submissions.first!
        XCTAssertEqual(submission.assignmentID, "2")
        XCTAssertEqual(submission.userID, "3")
    }

    func testNoHistoryDoesntDelete() {
        let context = Context(.course, id: "1")
        Submission.make(from: .make(assignment_id: "2", attempt: 2, late: false, user_id: "3"))
        Submission.make(from: .make(assignment_id: "2", attempt: 1, user_id: "3"))
        let apiSubmission = APISubmission.make(
            assignment_id: "2",
            attempt: 2,
            late: true,
            user_id: "3"
        )

        let getSubmission = GetSubmission(context: context, assignmentID: "2", userID: "3")
        getSubmission.write(response: apiSubmission, urlResponse: nil, to: databaseClient)

        let submissions: [Submission] = databaseClient.fetch()
        XCTAssertEqual(submissions.count, 2)
        let submission = submissions.first(where: { $0.attempt == 2 })!
        XCTAssertEqual(submission.assignmentID, "2")
        XCTAssertEqual(submission.userID, "3")
        XCTAssertEqual(submission.late, true)
    }

    func testCacheKey() {
        let getSubmission = GetSubmission(context: .course("1"), assignmentID: "2", userID: "3")
        XCTAssertEqual(getSubmission.cacheKey, "get-1-2-3-submission")
    }

    func testRequest() {
        let getSubmission = GetSubmission(context: .course("1"), assignmentID: "2", userID: "3")
        XCTAssertEqual(getSubmission.request.path, "courses/1/assignments/2/submissions/3")
    }

    func testScope() {
        let getSubmission = GetSubmission(context: .course("1"), assignmentID: "2", userID: "3")
        let scope = Scope(
            predicate: NSPredicate(
                format: "%K == %@ AND %K == %@",
                #keyPath(Submission.assignmentID),
                "2",
                #keyPath(Submission.userID),
                "3"
            ),
            order: [NSSortDescriptor(key: #keyPath(Submission.attempt), ascending: false)]
        )
        XCTAssertEqual(getSubmission.scope, scope)
    }

    func testGetSubmissions() {
        let useCase = GetSubmissions(context: .course("1"), assignmentID: "1")
        XCTAssertEqual(useCase.cacheKey, "courses/1/assignments/1/submissions")
        XCTAssertEqual(useCase.request.assignmentID, "1")
        XCTAssertEqual(useCase.scope.order, [
            NSSortDescriptor(key: #keyPath(Submission.user.sortableName), naturally: true),
            NSSortDescriptor(key: #keyPath(Submission.sortableName), naturally: true),
            NSSortDescriptor(key: #keyPath(Submission.userID), naturally: true)
        ])
        useCase.shuffled = true
        XCTAssertEqual(useCase.scope.order, [NSSortDescriptor(key: #keyPath(Submission.shuffleOrder), ascending: true)])
        XCTAssertEqual(useCase.scope.predicate, NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(key: #keyPath(Submission.assignmentID), equals: "1"),
            NSPredicate(key: #keyPath(Submission.isLatest), equals: true),
            NSCompoundPredicate(orPredicateWithSubpredicates: [
                NSPredicate(format: "%K.@count == 0", #keyPath(Submission.enrollments)),
                NSPredicate(format: "NONE %K IN %@", #keyPath(Submission.enrollments.stateRaw), ["inactive", "invited"]),
                NSCompoundPredicate(andPredicateWithSubpredicates: [
                    NSPredicate(format: "ANY %K IN %@", #keyPath(Submission.enrollments.stateRaw), ["active"]),
                    NSPredicate(format: "ANY %K != nil", #keyPath(Submission.enrollments.courseSectionID))
                ])
            ])
        ]))

        useCase.filter = [.late]
        XCTAssertEqual(useCase.scope.predicate, NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(key: #keyPath(Submission.assignmentID), equals: "1"),
            NSPredicate(key: #keyPath(Submission.isLatest), equals: true),
            NSCompoundPredicate(orPredicateWithSubpredicates: [
                NSPredicate(format: "%K.@count == 0", #keyPath(Submission.enrollments)),
                NSPredicate(format: "NONE %K IN %@", #keyPath(Submission.enrollments.stateRaw), ["inactive", "invited"]),
                NSCompoundPredicate(andPredicateWithSubpredicates: [
                    NSPredicate(format: "ANY %K IN %@", #keyPath(Submission.enrollments.stateRaw), ["active"]),
                    NSPredicate(format: "ANY %K != nil", #keyPath(Submission.enrollments.courseSectionID))
                ])
            ]),
            NSPredicate(key: #keyPath(Submission.late), equals: true)
        ]))
    }

    func testGetSubmissionsFilterRawValue() {
        typealias Status = GetSubmissions.Filter.Status
        XCTAssertEqual(Status(rawValue: "bogus"), nil)
        XCTAssertEqual(Status(rawValue: "late"), .late)
        XCTAssertEqual(Status.late.rawValue, "late")
        XCTAssertEqual(Status(rawValue: "not_submitted"), .notSubmitted)
        XCTAssertEqual(Status.notSubmitted.rawValue, "not_submitted")
        XCTAssertEqual(Status(rawValue: "submitted"), .submitted)
        XCTAssertEqual(Status.submitted.rawValue, "submitted")
        XCTAssertEqual(Status(rawValue: "graded"), .graded)
        XCTAssertEqual(Status.graded.rawValue, "graded")
    }

    func testGetSubmissionsFilterPredicate() {
        typealias Filter = GetSubmissions.Filter
        XCTAssertEqual(Filter.Status.late.predicate, NSPredicate(key: #keyPath(Submission.late), equals: true))
        XCTAssertEqual(
            Filter.Status.notSubmitted.predicate,
            NSCompoundPredicate(type: .or, subpredicates: [
                NSPredicate(
                    format: "workflowStateRaw == 'unsubmitted' AND excused != true AND customGradeStatusId == nil"
                ),
                NSPredicate(
                    format: "workflowStateRaw == 'graded' AND submittedAt == nil AND scoreRaw == nil"
                )
            ])
        )
        XCTAssertEqual(Filter.status(.graded).predicate, NSPredicate(format: "%K == true OR %K != nil OR (%K != nil AND %K == 'graded')",
            #keyPath(Submission.excused),
            #keyPath(Submission.customGradeStatusId),
            #keyPath(Submission.scoreRaw),
            #keyPath(Submission.workflowStateRaw)
        ))
        XCTAssertEqual(Filter.scoreMoreThan(100).predicate, NSPredicate(format: "%K > %@", #keyPath(Submission.scoreRaw), NSNumber(value: 100.0)))
        XCTAssertEqual(Filter.scoreLessThan(0).predicate, NSPredicate(format: "%K < %@", #keyPath(Submission.scoreRaw), NSNumber(value: 0.0)))
        XCTAssertEqual(Filter.section("1", "c").predicate, NSPredicate(format: "ANY %K IN %@", #keyPath(Submission.enrollments.courseSectionID), [ "1", "c" ]))
    }

    func testGetSubmissionsFilterName() {
        typealias Filter = GetSubmissions.Filter
        User.make(from: .make(short_name: "Me"))
        CourseSection.make(from: .make(id: "1", name: "One"))
        CourseSection.make(from: .make(id: "2", name: "Two"))
        Enrollment.make(from: .make(id: "1", course_id: "1", user_id: "1"))
        Enrollment.make(from: .make(id: "2", course_id: "1", user_id: "2"))
        Submission.make(from: .make(assignment: .make(), id: "1", user_id: "1"))
        Submission.make(from: .make(id: "2", user_id: "2"))

        XCTAssertEqual(Filter.Status.late.name, "Late")
        XCTAssertEqual(Filter.Status.notSubmitted.name, "Not Submitted")
        XCTAssertEqual(Filter.Status.submitted.name, "Submitted")
        XCTAssertEqual(Filter.Status.graded.name, "Graded")

        XCTAssertEqual(Filter.Score.moreThan(100).name, "Scored More than 100")
        XCTAssertEqual(Filter.Score.lessThan(0).name, "Scored Less than 0")
    }

    func testGroupSubmissionWithIndividualGradesOrder() {
        let date = Date()
        let group = APISubmission.Group(id: nil, name: "Group 1")
        Submission.save([
            APISubmission.make(group: group, id: "1", submission_history: [], submitted_at: date, user: .make(id: "B2", sortable_name: "B"), user_id: "B2"),
            APISubmission.make(group: group, id: "2", submission_history: [], submitted_at: date, user: .make(id: "B1", sortable_name: "B"), user_id: "B1"),
            APISubmission.make(group: group, id: "3", submission_history: [], submitted_at: date, user: .make(id: "C", sortable_name: "C"), user_id: "C"),
            APISubmission.make(group: group, id: "4", submission_history: [], submitted_at: date, user: .make(id: "A", sortable_name: "A"), user_id: "A")
        ], in: databaseClient)

        let testee = GetSubmissions(context: .course("1"), assignmentID: "1")
        let fetchedSubmissions: [Submission] = databaseClient.fetch(scope: testee.scope)
        XCTAssertEqual(fetchedSubmissions[0].id, "4")
        XCTAssertEqual(fetchedSubmissions[1].id, "2")
        XCTAssertEqual(fetchedSubmissions[2].id, "1")
        XCTAssertEqual(fetchedSubmissions[3].id, "3")
    }

    func testDeletesOldSubmissions() {
        Submission.save(.make(attempt: 0, workflow_state: .unsubmitted), in: databaseClient)
        XCTAssertEqual((databaseClient.fetch() as [Submission]).count, 1)

        let testee = GetSubmissions(context: .course("1"), assignmentID: "1", shuffled: false, filter: [.submitted])
        // Simulate Store executing these after API fetch completes
        testee.reset(context: databaseClient)
        testee.write(response: [.make(attempt: 1, workflow_state: .submitted)], urlResponse: nil, to: databaseClient)

        XCTAssertEqual((databaseClient.fetch() as [Submission]).count, 1)
    }

    func testSortMode() {
        // 1
        let useCase = GetSubmissions(context: .course("1"), assignmentID: "1", sortMode: .studentSortableName)

        XCTAssertEqual(useCase.scope.order, [
            NSSortDescriptor(key: #keyPath(Submission.user.sortableName), naturally: true),
            NSSortDescriptor(key: #keyPath(Submission.sortableName), naturally: true),
            NSSortDescriptor(key: #keyPath(Submission.userID), naturally: true)
        ])

        useCase.sortMode = .studentName
        XCTAssertEqual(useCase.scope.order, [
            NSSortDescriptor(key: #keyPath(Submission.user.name), naturally: true),
            NSSortDescriptor(key: #keyPath(Submission.userID), naturally: true)
        ])

        useCase.sortMode = .submissionDate
        XCTAssertEqual(useCase.scope.order, [
            NSSortDescriptor(key: #keyPath(Submission.submittedAt), ascending: true),
            NSSortDescriptor(key: #keyPath(Submission.userID), naturally: true)
        ])

        XCTAssertEqual(useCase.sortMode.query, URLQueryItem(name: "sort", value: "submissionDate"))

        useCase.sortMode = .submissionStatus
        XCTAssertEqual(useCase.scope.order, [
            NSSortDescriptor(key: #keyPath(Submission.workflowStateRaw), naturally: true),
            NSSortDescriptor(key: #keyPath(Submission.userID), naturally: true)
        ])

        XCTAssertEqual(useCase.sortMode.query, URLQueryItem(name: "sort", value: "submissionStatus"))
    }

    func testDifferentiationTagsFilterPredicate() throws {
        typealias Filter = GetSubmissions.Filter

        // Create users
        let user1 = User.save(.make(id: "1", name: "User 1"), in: databaseClient)
        let user2 = User.save(.make(id: "2", name: "User 2"), in: databaseClient)
        let user3 = User.save(.make(id: "3", name: "User 3"), in: databaseClient)

        // Create user group set
        let groupSet: CDUserGroupSet = databaseClient.insert()
        groupSet.id = "groupset1"
        groupSet.name = "Differentiation Tags"
        groupSet.courseId = "course1"

        // Create user groups (differentiation tags)
        let tag1: CDUserGroup = databaseClient.insert()
        tag1.id = "tag1"
        tag1.name = "Tag 1"
        tag1.isDifferentiationTag = true
        tag1.parentGroupSet = groupSet
        tag1.userIdsInGroup = Set(["1", "2"])

        let tag2: CDUserGroup = databaseClient.insert()
        tag2.id = "tag2"
        tag2.name = "Tag 2"
        tag2.isDifferentiationTag = true
        tag2.parentGroupSet = groupSet
        tag2.userIdsInGroup = Set(["2", "3"])

        // Connect users to their groups
        user1.userGroups = Set([tag1])
        user2.userGroups = Set([tag1, tag2])
        user3.userGroups = Set([tag2])

        // Create submissions
        let submission1 = Submission.save(.make(id: "1", user_id: "1"), in: databaseClient)
        let submission2 = Submission.save(.make(id: "2", user_id: "2"), in: databaseClient)
        let submission3 = Submission.save(.make(id: "3", user_id: "3"), in: databaseClient)

        submission1.user = user1
        submission2.user = user2
        submission3.user = user3

        try databaseClient.save()

        // Test filtering by tag1 - should return submissions for users 1 and 2
        let tag1Filter = [Filter.DifferentiationTag(tagID: "tag1")]
        let tag1Results: [Submission] = databaseClient.fetch(scope: .init(predicate: tag1Filter.predicate!, order: []))
        XCTAssertEqual(tag1Results.count, 2)
        XCTAssertTrue(tag1Results.contains { $0.userID == "1" })
        XCTAssertTrue(tag1Results.contains { $0.userID == "2" })

        // Test filtering by tag2 - should return submissions for users 2 and 3
        let tag2Filter = [Filter.DifferentiationTag(tagID: "tag2")]
        let tag2Results: [Submission] = databaseClient.fetch(scope: .init(predicate: tag2Filter.predicate!, order: []))
        XCTAssertEqual(tag2Results.count, 2)
        XCTAssertTrue(tag2Results.contains { $0.userID == "2" })
        XCTAssertTrue(tag2Results.contains { $0.userID == "3" })

        // Test filtering by both tags - should return all submissions (union)
        let bothTagsFilter = [Filter.DifferentiationTag(tagID: "tag1"), Filter.DifferentiationTag(tagID: "tag2")]
        let bothTagsResults: [Submission] = databaseClient.fetch(scope: .init(predicate: bothTagsFilter.predicate!, order: []))
        XCTAssertEqual(bothTagsResults.count, 3)

        // Test empty filter - should return nil predicate
        let emptyFilter: [Filter.DifferentiationTag] = []
        XCTAssertNil(emptyFilter.predicate)
    }

    func testUsersWithoutTagsFilterPredicate() throws {
        typealias Filter = GetSubmissions.Filter

        // Create users
        let userWithTags = User.save(.make(id: "1", name: "User With Tags"), in: databaseClient)
        let userWithoutTags = User.save(.make(id: "2", name: "User Without Tags"), in: databaseClient)
        let userWithRegularGroup = User.save(.make(id: "3", name: "User With Regular Group"), in: databaseClient)

        // Create user group set
        let groupSet: CDUserGroupSet = databaseClient.insert()
        groupSet.id = "groupset1"
        groupSet.name = "Test Groups"
        groupSet.courseId = "course1"

        // Create a differentiation tag
        let diffTag: CDUserGroup = databaseClient.insert()
        diffTag.id = "difftag1"
        diffTag.name = "Differentiation Tag"
        diffTag.isDifferentiationTag = true
        diffTag.parentGroupSet = groupSet
        diffTag.userIdsInGroup = Set(["1"])

        // Create a regular (non-differentiation) group
        let regularGroup: CDUserGroup = databaseClient.insert()
        regularGroup.id = "regular1"
        regularGroup.name = "Regular Group"
        regularGroup.isDifferentiationTag = false
        regularGroup.parentGroupSet = groupSet
        regularGroup.userIdsInGroup = Set(["3"])

        // Connect users to their groups
        userWithTags.userGroups = Set([diffTag])
        userWithoutTags.userGroups = Set() // No groups
        userWithRegularGroup.userGroups = Set([regularGroup]) // Only regular group, no differentiation tags

        // Create submissions
        let submission1 = Submission.save(.make(id: "1", user_id: "1"), in: databaseClient)
        let submission2 = Submission.save(.make(id: "2", user_id: "2"), in: databaseClient)
        let submission3 = Submission.save(.make(id: "3", user_id: "3"), in: databaseClient)

        submission1.user = userWithTags
        submission2.user = userWithoutTags
        submission3.user = userWithRegularGroup

        try databaseClient.save()

        // Test filtering by "users without tags" - should return submissions for users 2 and 3
        let usersWithoutTagsFilter = [Filter.DifferentiationTag(tagID: Filter.DifferentiationTag.UsersWithoutTagsID)]
        let results: [Submission] = databaseClient.fetch(scope: .init(predicate: usersWithoutTagsFilter.predicate!, order: []))

        XCTAssertEqual(results.count, 2)
        XCTAssertTrue(results.contains { $0.userID == "2" }) // User with no groups
        XCTAssertTrue(results.contains { $0.userID == "3" }) // User with only regular groups
        XCTAssertFalse(results.contains { $0.userID == "1" }) // User with differentiation tags should be excluded

        // Test combining "users without tags" with regular tag filter
        let combinedFilter = [
            Filter.DifferentiationTag(tagID: Filter.DifferentiationTag.UsersWithoutTagsID),
            Filter.DifferentiationTag(tagID: "difftag1")
        ]
        let combinedResults: [Submission] = databaseClient.fetch(scope: .init(predicate: combinedFilter.predicate!, order: []))

        // Should return all submissions (union of both filters)
        XCTAssertEqual(combinedResults.count, 3)
        XCTAssertTrue(combinedResults.contains { $0.userID == "1" }) // From regular tag filter
        XCTAssertTrue(combinedResults.contains { $0.userID == "2" }) // From users without tags filter
        XCTAssertTrue(combinedResults.contains { $0.userID == "3" }) // From users without tags filter
    }
    // MARK: - A page can be open on a hand-in

    func test_load_shouldKeepTheObjectOfAHandInThatComesAgain() {
        let first = Submission.make(from: .make(assignment_id: "2", attempt: 1, user_id: "user 1"))
        let second = Submission.make(from: .make(assignment_id: "2", attempt: 2, user_id: "user 1"))
        Submission.make(from: .make(assignment_id: "2", id: "id 2", user_id: "user 2"))
        let list = GetSubmissions(context: .course("1"), assignmentID: "2")
        api.mock(list, value: [
            .make(
                assignment_id: "2",
                attempt: 2,
                score: 42,
                submission_history: [
                    .make(assignment_id: "2", attempt: 1, user_id: "user 1"),
                    .make(assignment_id: "2", attempt: 2, user_id: "user 1")
                ],
                user_id: "user 1"
            )
        ])

        // WHEN
        list.fetch(environment: environment, force: true)

        // THEN
        let saved: [Submission] = databaseClient.fetch(nil, sortDescriptors: [NSSortDescriptor(key: "attempt", ascending: true)])
        XCTAssertEqual(saved, [first, second])
        XCTAssertEqual(second.score, 42)
        XCTAssertEqual(first.isLatest, false)
    }

    func test_load_shouldDeleteOldHandInsOnlyAfterTheLastPage() {
        let kept = Submission.make(from: .make(assignment_id: "2", id: "id 1", user_id: "user 1"))
        Submission.make(from: .make(assignment_id: "2", id: "id 2", user_id: "user 2"))
        let list = GetSubmissions(context: .course("1"), assignmentID: "2")
        let nextPage = HTTPURLResponse(next: "https://some.domain.com/next")

        // WHEN
        list.reset(context: databaseClient)
        list.write(response: [.make(assignment_id: "2", id: "id 3", user_id: "user 3")], urlResponse: nextPage, to: databaseClient)
        // THEN
        XCTAssertEqual((databaseClient.fetch() as [Submission]).count, 3)

        // WHEN
        list.write(response: [.make(assignment_id: "2", id: "id 1", user_id: "user 1")], urlResponse: nil, to: databaseClient)
        // THEN
        let saved: [Submission] = databaseClient.fetch()
        XCTAssertEqual(Set(saved.map(\.id)), ["id 1", "id 3"])
        XCTAssertEqual(saved.contains(kept), true)
    }

    /// The server sends the history with each hand-in, also an empty one. The app takes that for the mark of the newest attempt, and the page of a
    /// student has only those.
    func test_loadOfOneStudent_shouldKeepTheObjectOfAHandInThatComesAgain() {
        let kept = Submission.make(from: .make(assignment_id: "2", id: "id 1", submission_history: [], user_id: "user 1"))
        Submission.make(from: .make(assignment_id: "3", id: "id 2", submission_history: [], user_id: "user 1"))
        let other = Submission.make(from: .make(assignment_id: "2", id: "id 3", submission_history: [], user_id: "user 2"))
        let load = GetSubmissionsForStudent(context: .course("1"), studentID: "user 1")
        api.mock(load, value: [.make(assignment_id: "2", id: "id 1", submission_history: [], user_id: "user 1")])

        load.fetch(environment: environment, force: true)

        XCTAssertEqual(Set(databaseClient.fetch() as [Submission]), [kept, other])
    }

    func test_loadOfOneStudent_shouldKeepTheHandInsInOtherCourses() {
        let here = APIAssignment.make(course_id: "1", id: "2")
        let gone = APIAssignment.make(course_id: "1", id: "3")
        let elsewhere = APIAssignment.make(course_id: "42", id: "4")
        Submission.make(from: .make(assignment: here, assignment_id: "2", id: "id 1", submission_history: [], user_id: "user 1"))
        Submission.make(from: .make(assignment: gone, assignment_id: "3", id: "id 2", submission_history: [], user_id: "user 1"))
        Submission.make(from: .make(assignment: elsewhere, assignment_id: "4", id: "id 3", submission_history: [], user_id: "user 1"))
        let load = GetSubmissionsForStudent(context: .course("1"), studentID: "user 1")
        api.mock(load, value: [.make(assignment: here, assignment_id: "2", id: "id 1", submission_history: [], user_id: "user 1")])

        load.fetch(environment: environment, force: true)

        XCTAssertEqual(Set((databaseClient.fetch() as [Submission]).map(\.id)), ["id 1", "id 3"])
        XCTAssertEqual((databaseClient.fetch(scope: load.scope) as [Submission]).map(\.id), ["id 1"])
    }

    func test_loadOfOneStudent_whenAnotherStudentHasTheSameTasks_shouldKeepTheHandInsInOtherCourses() {
        let here = APIAssignment.make(course_id: "1", id: "2")
        let elsewhere = APIAssignment.make(course_id: "42", id: "4")
        for user in ["user 1", "user 2"] {
            Submission.make(from: .make(assignment: here, assignment_id: "2", id: "here \(user)", submission_history: [], user_id: user))
            Submission.make(from: .make(assignment: elsewhere, assignment_id: "4", id: "elsewhere \(user)", submission_history: [], user_id: user))
        }
        let load = GetSubmissionsForStudent(context: .course("1"), studentID: "user 1")
        api.mock(load, value: [])

        load.fetch(environment: environment, force: true)

        XCTAssertEqual(
            Set((databaseClient.fetch() as [Submission]).map(\.id)),
            ["elsewhere user 1", "here user 2", "elsewhere user 2"]
        )
        XCTAssertEqual((databaseClient.fetch(scope: load.scope) as [Submission]).count, 0)
    }

    func test_earlierAttempt_whenTheNewestStateIsEmpty_shouldNotTakeItsPlace() {
        let empty = Submission.make(from: .make(assignment_id: "2", id: "id 1", submitted_at: nil, user_id: "user 1"))

        Submission.save(
            .make(
                assignment_id: "2",
                attempt: nil,
                id: "id 1",
                submission_history: [.make(assignment_id: "2", attempt: 1, id: "id 1", user_id: "user 1")],
                submitted_at: nil,
                user_id: "user 1",
                workflow_state: .unsubmitted
            ),
            in: databaseClient
        )

        let saved: [Submission] = databaseClient.fetch(nil, sortDescriptors: [NSSortDescriptor(key: "attempt", ascending: true)])
        XCTAssertEqual(saved.map(\.attempt), [0, 1])
        XCTAssertEqual(saved.map(\.isLatest), [true, false])
        XCTAssertEqual(saved.first, empty)
        XCTAssertEqual(Submission.newest(assignmentID: "2", userID: "user 1", in: databaseClient), empty)
    }

    func test_load_whenAnAnswerBreaksOff_shouldBeRightAfterTheNextOne() {
        let kept = Submission.make(from: .make(assignment_id: "2", id: "id 1", user_id: "user 1"))
        Submission.make(from: .make(assignment_id: "2", id: "id 2", user_id: "user 2"))
        let list = GetSubmissions(context: .course("1"), assignmentID: "2")
        let nextPage = HTTPURLResponse(next: "https://some.domain.com/next")
        let firstPage: [APISubmission] = [.make(assignment_id: "2", id: "id 3", user_id: "user 3")]

        // WHEN the second page does not come
        list.reset(context: databaseClient)
        list.write(response: firstPage, urlResponse: nextPage, to: databaseClient)
        // THEN
        XCTAssertEqual(Set((databaseClient.fetch() as [Submission]).map(\.id)), ["id 1", "id 2", "id 3"])

        // WHEN
        list.reset(context: databaseClient)
        list.write(response: firstPage, urlResponse: nextPage, to: databaseClient)
        list.write(response: [.make(assignment_id: "2", id: "id 1", user_id: "user 1")], urlResponse: nil, to: databaseClient)
        // THEN
        let saved: [Submission] = databaseClient.fetch()
        XCTAssertEqual(saved.map(\.id).sorted(), ["id 1", "id 3"])
        XCTAssertEqual(saved.contains(kept), true)
    }

    func test_firstHandIn_shouldTakeThePlaceOfTheEmptyOne() {
        let empty = Submission.make(from: .make(assignment_id: "2", id: "id 1", submitted_at: nil, user_id: "user 1"))

        // WHEN one student is read, and not the list
        let read = GetSubmission(context: .course("1"), assignmentID: "2", userID: "user 1")
        api.mock(read, value: .make(
            assignment_id: "2",
            attempt: 2,
            id: "id 1",
            submission_history: [
                .make(assignment_id: "2", attempt: 1, id: "id 1", user_id: "user 1"),
                .make(assignment_id: "2", attempt: 2, id: "id 1", user_id: "user 1")
            ],
            user_id: "user 1"
        ))
        read.fetch(environment: environment, force: true)

        // THEN
        let saved: [Submission] = databaseClient.fetch(nil, sortDescriptors: [NSSortDescriptor(key: "attempt", ascending: true)])
        XCTAssertEqual(saved.map(\.attempt), [1, 2])
        XCTAssertEqual(saved.last, empty)
        XCTAssertEqual(saved.map(\.isLatest), [false, true])
    }

    // MARK: - Matrix

    func test_write_whenAMatrixWasRemovedOnTheWeb_shouldDeleteItOnThePhone() {
        makeHandInWithMatrix(id: "id 1", userID: "user 1")
        makeHandInWithMatrix(id: "id 2", userID: "user 2")
        makeHandInWithMatrix(id: "id 3", userID: "user 3")

        // WHEN the list loads again
        let list = GetSubmissions(context: .course("1"), assignmentID: "2")
        api.mock(list, value: [
            .make(assignment_id: "2", id: "id 1", user_id: "user 1"),
            .make(assignment_id: "2", id: "id 2", rubric_assessment: ["criterion": .init(points: 42)], user_id: "user 2")
        ])
        list.fetch(environment: environment, force: true)
        // THEN
        XCTAssertEqual(matrix("id 1"), [:])
        XCTAssertEqual(matrix("id 2"), ["criterion": .init(points: 42)])
        XCTAssertEqual(matrix("id 3"), ["criterion": .init(points: 7)])

        // WHEN one student loads again
        let one = GetSubmission(context: .course("1"), assignmentID: "2", userID: "user 3")
        one.write(response: .make(assignment_id: "2", id: "id 3", user_id: "user 3"), urlResponse: nil, to: databaseClient)
        // THEN
        XCTAssertEqual(matrix("id 3"), [:])
    }

    /// All attempts have the number of the hand-in, and the server gives the matrix only with the hand-in itself.
    func test_load_whenEarlierAttemptsComeWithoutTheField_shouldKeepTheMatrixOfTheHandIn() {
        let handIn = APISubmission.make(
            assignment_id: "2",
            attempt: 2,
            id: "id 1",
            rubric_assessment: ["criterion": .init(comments: "some note", points: 42)],
            submission_history: [
                .make(assignment_id: "2", attempt: 1, id: "id 1", user_id: "user 1"),
                .make(assignment_id: "2", attempt: 2, id: "id 1", user_id: "user 1")
            ],
            user_id: "user 1"
        )
        let course = Context.course("1")
        let list = GetSubmissions(context: course, assignmentID: "2")
        let one = GetSubmission(context: course, assignmentID: "2", userID: "user 1")
        let ofStudent = GetSubmissionsForStudent(context: course, studentID: "user 1")
        let comments = GetSubmissionComments(context: course, assignmentID: "2", userID: "user 1")
        let database = databaseClient
        let loads: [(name: String, write: () -> Void)] = [
            ("list", { list.write(response: [handIn], urlResponse: nil, to: database) }),
            ("one", { one.write(response: handIn, urlResponse: nil, to: database) }),
            ("of student", { ofStudent.write(response: [handIn], urlResponse: nil, to: database) }),
            ("comments", { comments.write(response: handIn, urlResponse: nil, to: database) })
        ]

        for load in loads {
            databaseClient.delete(databaseClient.fetch() as [Submission])
            databaseClient.delete(databaseClient.fetch() as [RubricAssessment])

            // WHEN it comes for the first time, and then again
            for _ in 1...2 {
                load.write()
                // THEN
                XCTAssertEqual(matrix("id 1"), ["criterion": .init(comments: "some note", points: 42)], load.name)
                XCTAssertEqual((databaseClient.fetch() as [Submission]).count, 2, load.name)
            }
        }
    }

    func test_load_whenAMatrixIsSavedAfterTheQuestion_shouldKeepTheSavedOne() {
        makeHandInWithMatrix(id: "id 1", userID: "user 1")
        makeHandInWithMatrix(id: "id 2", userID: "user 2")
        let list = GetSubmissions(context: .course("1"), assignmentID: "2")
        let answer = api.mock(list, value: [
            .make(assignment_id: "2", id: "id 1", user_id: "user 1"),
            .make(assignment_id: "2", id: "id 2", user_id: "user 2")
        ])
        answer.suspend()
        list.fetch(environment: environment, force: true)

        // WHEN
        let grade = GradeSubmission(courseID: "1", assignmentID: "2", userID: "user 1", rubricAssessment: ["criterion": .init(points: 42)])
        api.mock(grade, value: .make(assignment_id: "2", id: "id 1", user_id: "user 1"))
        grade.fetch(environment: environment)
        answer.resume()
        // THEN
        XCTAssertEqual(matrix("id 1"), ["criterion": .init(points: 42)])
        XCTAssertEqual(matrix("id 2"), [:])

        // WHEN an older answer to the question for the comments comes
        let comments = GetSubmissionComments(context: .course("1"), assignmentID: "2", userID: "user 1")
        let older = api.mock(comments, value: .make(
            assignment_id: "2", id: "id 1", rubric_assessment: ["criterion": .init(points: 7)], user_id: "user 1"
        ))
        older.suspend()
        comments.fetch(environment: environment, force: true)
        grade.fetch(environment: environment)
        older.resume()
        // THEN
        XCTAssertEqual(matrix("id 1"), ["criterion": .init(points: 42)])

        // WHEN the question comes after the save
        answer.suspend()
        list.fetch(environment: environment, force: true)
        answer.resume()
        // THEN
        XCTAssertEqual(matrix("id 1"), [:])
    }

    func test_read_whenAnotherAnswerIsNewer_shouldNotTakeTheResultBack() {
        let submission = Submission.make(from: makeAnswer(score: 5), in: databaseClient)
        let read = GetSubmission(context: .course("1"), assignmentID: "2", userID: "user 1")
        let grade = GradeSubmission(courseID: "1", assignmentID: "2", userID: "user 1", grade: "7")

        // WHEN a result is saved after the question
        var older = api.mock(read, value: makeAnswer(score: 5))
        older.suspend()
        read.fetch(environment: environment, force: true)
        api.mock(grade, value: makeAnswer(score: 7))
        grade.fetch(environment: environment)
        older.resume()
        // THEN
        XCTAssertEqual(submission.enteredScore, 7)
        XCTAssertEqual(submission.score, 7)

        // WHEN a comment was on its way before the save
        let comment = PutSubmissionComment(
            courseID: "1", assignmentID: "2", userID: "user 1", text: "some comment", isGroupComment: false, attempt: nil
        )
        older = api.mock(comment, value: makeAnswer(score: 7))
        older.suspend()
        comment.fetch(environment: environment)
        api.mock(grade, value: makeAnswer(score: 8))
        grade.fetch(environment: environment)
        older.resume()
        // THEN
        XCTAssertEqual(submission.enteredScore, 8)

        // WHEN the answer to a newer question comes first
        older = api.mock(read, value: makeAnswer(score: 8))
        older.suspend()
        read.fetch(environment: environment, force: true)
        let newer = GetSubmission(context: .course("1"), assignmentID: "2", userID: "user 1")
        api.mock(newer, value: makeAnswer(score: 9))
        newer.fetch(environment: environment, force: true)
        XCTAssertEqual(submission.enteredScore, 9)
        older.resume()
        // THEN
        XCTAssertEqual(submission.enteredScore, 9)
    }

    func test_matrixThatSetsNoResult_whenItsAnswerComesAfterANewerResult_shouldLeaveTheResult() {
        let submission = Submission.make(from: makeAnswer(score: 5), in: databaseClient)
        let matrix = GradeSubmission(
            courseID: "1",
            assignmentID: "2",
            userID: "user 1",
            rubricAssessment: ["criterion": .init(points: 4)],
            matrixSetsResult: false
        )
        let grade = GradeSubmission(courseID: "1", assignmentID: "2", userID: "user 1", grade: "7")

        // WHEN
        let older = api.mock(matrix, value: makeAnswer(score: 5))
        older.suspend()
        matrix.fetch(environment: environment)
        api.mock(grade, value: makeAnswer(score: 7))
        grade.fetch(environment: environment)
        older.resume()
        // THEN
        XCTAssertEqual(submission.enteredScore, 7)
        XCTAssertEqual(submission.rubricAssessments?["criterion"]?.points, 4)

        // WHEN nothing newer has come
        api.mock(matrix, value: makeAnswer(score: 8))
        matrix.fetch(environment: environment)
        // THEN
        XCTAssertEqual(submission.enteredScore, 8)
    }

    func test_save_whenTheAnswerNeverHasAMatrix_shouldKeepThatOfThePhone() {
        makeHandInWithMatrix(id: "id 1", userID: "user 1")

        Submission.save(.make(assignment_id: "2", id: "id 1", user_id: "user 1"), in: databaseClient)

        XCTAssertEqual(matrix("id 1"), ["criterion": .init(points: 7)])
    }

    // MARK: - Private helpers

    private func makeAnswer(score: Double) -> APISubmission {
        .make(assignment_id: "2", entered_score: score, id: "id 1", score: score, user_id: "user 1")
    }

    private func makeHandInWithMatrix(id: String, userID: String) {
        Submission.make(
            from: .make(assignment_id: "2", id: id, rubric_assessment: ["criterion": .init(points: 7)], user_id: userID),
            in: databaseClient
        )
    }

    private func matrix(_ submissionID: String) -> APIRubricAssessmentMap {
        RubricAssessment.matrix(submissionID: submissionID, in: databaseClient)
    }
}
