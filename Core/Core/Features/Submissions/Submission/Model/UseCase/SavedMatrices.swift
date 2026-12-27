//
// This file is part of a modified copy of Canvas.
// Copyright (C) 2026-present  The contributors of this copy.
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

import CoreData
import Foundation

/// Which matrix and which result this phone has saved on the server, and when. An answer that was asked for before a save can come after it, and
/// it still has the older ones. Without this, an older matrix would take the place of the saved one, and the next choice would send it. And the
/// page would show an older result, and nobody would say that the server has another one. Two answers can change places in the same way.
public enum SavedMatrices {

    /// Counts the questions and the saves. A clock can jump.
    private static var count = 0
    private static var lastSaves: [String: Int] = [:]
    private static var lastResults: [String: Int] = [:]
    private static let lock = NSLock()

    /// - returns: The moment of a question. Call it before the request goes out.
    public static func ask() -> Int {
        lock.withLock {
            count += 1
            return count
        }
    }

    /// An answer is on the phone now. One to an older question must not take its place.
    static func didReadMatrix(submissionID: String, askedAt moment: Int) {
        lock.withLock { lastSaves[submissionID] = max(lastSaves[submissionID] ?? 0, moment) }
    }

    static func didReadResult(submissionID: String, askedAt moment: Int) {
        lock.withLock { lastResults[submissionID] = max(lastResults[submissionID] ?? 0, moment) }
    }

    static func didSave(submissionID: String) {
        lock.withLock {
            count += 1
            lastSaves[submissionID] = count
        }
    }

    /// Also for a status or a matrix, because the server answers each of them with the result.
    static func didSaveResult(submissionID: String) {
        lock.withLock {
            count += 1
            lastResults[submissionID] = count
        }
    }

    static func isResultSaved(submissionID: String, after moment: Int) -> Bool {
        lock.withLock { lastResults[submissionID] ?? 0 > moment }
    }

    static func isSaved(submissionID: String, after moment: Int) -> Bool {
        lock.withLock { lastSaves[submissionID] ?? 0 > moment }
    }
}

extension Submission {

    /// For the answer to a request that asks for the matrix. A field that is not there means that the hand-in has none.
    /// - parameters:
    ///   - moment: From `SavedMatrices.ask()`.
    static func saveWithMatrix(_ items: [APISubmission], askedAt moment: Int?, in context: NSManagedObjectContext) {
        let isOlder = { (item: APISubmission) in
            moment.map { SavedMatrices.isSaved(submissionID: item.id.value, after: $0) } ?? false
        }
        for var item in items {
            if isOlder(item) { item.rubric_assessment = nil }
            saveKeepingNewerResult(item, askedAt: moment, in: context)
        }
        RubricAssessment.deleteMatrices(missingIn: items.filter { !isOlder($0) }, in: context)
        if let moment { items.forEach { SavedMatrices.didReadMatrix(submissionID: $0.id.value, askedAt: moment) } }
    }

    /// - parameter moment: From `SavedMatrices.ask()`.
    public static func saveKeepingNewerResult(_ item: APISubmission, askedAt moment: Int?, in context: NSManagedObjectContext) {
        let isOlder = moment.map { SavedMatrices.isResultSaved(submissionID: item.id.value, after: $0) } ?? false
        let result = isOlder ? GradeSubmission.storedAttempt(of: item, in: context).map { StoredResult($0) } : nil
        let model = save(item, in: context)
        result?.write(to: model)
        if let moment { SavedMatrices.didReadResult(submissionID: item.id.value, askedAt: moment) }
    }
}

/// What `GradeSubmission` stores of an answer.
private struct StoredResult {
    private let customGradeStatusId: String?
    private let customGradeStatusName: String?
    private let enteredGrade: String?
    private let enteredScore: Double?
    private let excused: Bool
    private let grade: String?
    private let gradedAt: Date?
    private let gradeMatchesCurrentSubmission: Bool
    private let late: Bool
    private let latePolicyStatus: LatePolicyStatus?
    private let lateSeconds: Int
    private let missing: Bool
    private let pointsDeducted: Double?
    private let postedAt: Date?
    private let score: Double?
    private let workflowState: SubmissionWorkflowState

    init(_ model: Submission) {
        customGradeStatusId = model.customGradeStatusId
        customGradeStatusName = model.customGradeStatusName
        enteredGrade = model.enteredGrade
        enteredScore = model.enteredScore
        excused = model.excused
        grade = model.grade
        gradedAt = model.gradedAt
        gradeMatchesCurrentSubmission = model.gradeMatchesCurrentSubmission
        late = model.late
        latePolicyStatus = model.latePolicyStatus
        lateSeconds = model.lateSeconds
        missing = model.missing
        pointsDeducted = model.pointsDeducted
        postedAt = model.postedAt
        score = model.score
        workflowState = model.workflowState
    }

    func write(to model: Submission) {
        model.customGradeStatusId = customGradeStatusId
        model.customGradeStatusName = customGradeStatusName
        model.enteredGrade = enteredGrade
        model.enteredScore = enteredScore
        model.excused = excused
        model.grade = grade
        model.gradedAt = gradedAt
        model.gradeMatchesCurrentSubmission = gradeMatchesCurrentSubmission
        model.late = late
        model.latePolicyStatus = latePolicyStatus
        model.lateSeconds = lateSeconds
        model.missing = missing
        model.pointsDeducted = pointsDeducted
        model.postedAt = postedAt
        model.score = score
        model.workflowState = workflowState
    }
}
