//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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
import CoreData

public class GradeSubmission: APIUseCase {
    public typealias Model = Submission
    public typealias Response = APISubmission

    let courseID: String
    let assignmentID: String
    let userID: String
    let excused: Bool?
    let grade: String?
    let rubricAssessment: APIRubricAssessmentMap?
    let lateSeconds: Int?
    private let matrixSetsResult: Bool
    private var askedAt: Int?

    public var cacheKey: String? { nil }
    public var request: PutSubmissionGradeRequest {
        PutSubmissionGradeRequest(courseID: courseID, assignmentID: assignmentID, userID: userID, body: .init(
            submission: .init(excuse: excused, posted_grade: grade, seconds_late_override: lateSeconds),
            rubric_assessment: rubricAssessment
        ))
    }

    /// - parameter matrixSetsResult: False if the matrix is only for information. It then does not wait for a result that is on its way, and the
    ///   answers can come in any order.
    public init(
        courseID: String,
        assignmentID: String,
        userID: String,
        excused: Bool? = nil,
        grade: String? = nil,
        lateSeconds: Int? = nil,
        rubricAssessment: APIRubricAssessmentMap? = nil,
        matrixSetsResult: Bool = true
    ) {
        self.courseID = courseID
        self.assignmentID = assignmentID
        self.userID = userID
        self.excused = excused
        self.grade = grade
        self.lateSeconds = lateSeconds
        self.rubricAssessment = rubricAssessment
        self.matrixSetsResult = matrixSetsResult
    }

    /// The attempt of the answer on the phone. Nil if the student has handed in again and the phone does not know it: `write` stores nothing then.
    public static func storedAttempt(of item: APISubmission, in client: NSManagedObjectContext) -> Submission? {
        let predicate = NSPredicate(
            format: "%K == %@ AND %K == %@ AND %K == %d",
            #keyPath(Submission.assignmentID),
            item.assignment_id.value,
            #keyPath(Submission.userID),
            item.user_id.value,
            #keyPath(Submission.attempt),
            item.attempt ?? 0
        )
        return client.fetch(predicate).first
    }

    public func makeRequest(environment: AppEnvironment, completionHandler: @escaping RequestCallback) {
        askedAt = SavedMatrices.ask()
        environment.api.makeRequest(request, callback: completionHandler)
    }

    public func write(response: APISubmission?, urlResponse: URLResponse?, to client: NSManagedObjectContext) {
        guard let item = response, let model = Self.storedAttempt(of: item, in: client) else { return }
        if rubricAssessment == nil || matrixSetsResult {
            SavedMatrices.didSaveResult(submissionID: item.id.value)
            writeResult(of: item, to: model)
        } else if let askedAt, !SavedMatrices.isResultSaved(submissionID: item.id.value, after: askedAt) {
            // It says only which result the server had then, as a read does.
            SavedMatrices.didReadResult(submissionID: item.id.value, askedAt: askedAt)
            writeResult(of: item, to: model)
        }

        // The API submission response doesn't include rubrics, so we save what we posted.
        if let rubricAssessmentMap = rubricAssessment {
            SavedMatrices.didSave(submissionID: item.id.value)
            let allPredicate = NSPredicate(format: "%K == %@", #keyPath(RubricAssessment.submissionID), item.id.value)
            let all: [RubricAssessment] = client.fetch(allPredicate)
            client.delete(all)
            model.rubricAssesmentRaw = Set()
            for (k, v) in rubricAssessmentMap {
                let i = v as APIRubricAssessment
                let a = RubricAssessment.save(i, in: client, id: k, submissionID: item.id.value)
                model.rubricAssesmentRaw?.insert(a)
            }
        }
    }

    private func writeResult(of item: APISubmission, to model: Submission) {
        model.customGradeStatusId = item.custom_grade_status_id
        model.enteredGrade = item.entered_grade
        model.enteredScore = item.entered_score
        model.excused = item.excused ?? false
        model.grade = item.grade
        model.gradedAt = item.graded_at
        model.gradeMatchesCurrentSubmission = item.grade_matches_current_submission
        model.late = item.late == true
        model.latePolicyStatus = item.late_policy_status
        model.lateSeconds = item.seconds_late ?? 0
        model.missing = item.missing == true
        model.pointsDeducted = item.points_deducted
        model.postedAt = item.posted_at
        model.score = item.score
        model.workflowState = item.workflow_state
    }
}
