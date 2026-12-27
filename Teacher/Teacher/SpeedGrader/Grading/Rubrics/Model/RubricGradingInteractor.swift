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

import Combine
import Core

protocol RubricGradingInteractor: AnyObject {
    /// Who shows `showSaveError`. It must be weak: the choices go out also after the page has closed, and then nobody hears of an error there.
    var page: AnyObject? { get set }
    var assessments: AnyPublisher<APIRubricAssessmentMap, Never> { get }
    var isSaving: CurrentValueSubject<Bool, Never> { get }
    var showSaveError: PassthroughSubject<Error, Never> { get }
    var totalRubricScore: CurrentValueSubject<Double, Never> { get }
    var isRubricScoreAvailable: CurrentValueSubject<Bool, Never> { get }

    func clearRating(criterionId: String)
    func selectRating(criterionId: String, points: Double, ratingId: String)
    func hasAssessmentUserComment(criterionId: String) -> Bool
    func updateComment(criterionId: String, comment: String?)
    /// Also one that is still on its way.
    func savedNote(criterionId: String) -> String?
}

class RubricGradingInteractorLive: RubricGradingInteractor {

    // MARK: - Public Properties

    let assessments: AnyPublisher<APIRubricAssessmentMap, Never>
    let isSaving = CurrentValueSubject<Bool, Never>(false)
    let showSaveError = PassthroughSubject<Error, Never>()
    let totalRubricScore = CurrentValueSubject<Double, Never>(0)
    let isRubricScoreAvailable = CurrentValueSubject<Bool, Never>(false)
    weak var page: AnyObject?
    /// For an error after the page has closed.
    var showOnOtherPage: (String) -> Void

    // MARK: - Private Properties

    /// The choices of one teacher must not go out with the login of the next one.
    private let personID: String?
    private var assessmentsChangedDuringUpload = false
    private var subscriptions = Set<AnyCancellable>()
    private let assignment: Assignment
    private let submission: Submission
    /// Modification is only allowed internally to keep logic inside this class. Read-only values are accessible via the `assessments` property.
    private let assessmentsSubject = CurrentValueSubject<APIRubricAssessmentMap, Never>([:])
    private let env: AppEnvironment

    // MARK: - Public Methods

    /// While choices are on their way, a page that opens again gets the same sender. A new one would not know them, and each choice sends the
    /// whole matrix. So an older matrix could arrive last.
    static func sender(assignment: Assignment, submission: Submission, env: AppEnvironment) -> RubricGradingInteractorLive {
        env.root.keptForPerson[keptName(assignment: assignment, submission: submission)] as? RubricGradingInteractorLive
            ?? RubricGradingInteractorLive(assignment: assignment, submission: submission, env: env)
    }

    private static func keptName(assignment: Assignment, submission: Submission) -> String {
        "matrix/\(assignment.id)/\(submission.userID)"
    }

    init(
        assignment: Assignment,
        submission: Submission,
        env: AppEnvironment
    ) {
        self.assignment = assignment
        self.submission = submission
        self.assessments = assessmentsSubject.removeDuplicates().eraseToAnyPublisher()
        self.env = env
        personID = env.currentSession?.uniqueID
        showOnOtherPage = { env.topViewController?.snackBarOnScreen().showSnack($0, seconds: 6) }

        uploadGrades(onChangeOf: assessmentsSubject)
        calculateRubricScore(onChangeOf: assessmentsSubject)
        calculateRubricScoreAvailability(onChangeOf: assessmentsSubject, useRubricForGrading: assignment.useRubricForGrading)

        let loadedAssessments = (submission.rubricAssessments ?? [:]).mapValues { $0.apiEntity }
        assessmentsSubject.send(loadedAssessments)
    }

    /// Clears the grade but keeps the comment on the criterion.
    func clearRating(criterionId: String) {
        var assessments = assessmentsSubject.value
        let assessmentForCriterion = assessments[criterionId]
        assessments[criterionId] = APIRubricAssessment(comments: assessmentForCriterion?.comments)
        assessmentsSubject.send(assessments)
    }

    /// Selects the given rating on the criterion while keeping the previously added comment.
    func selectRating(
        criterionId: String,
        points: Double,
        ratingId: String
    ) {
        var assessments = assessmentsSubject.value
        let oldCommentOnCriterion = assessments[criterionId]?.comments
        assessments[criterionId] = APIRubricAssessment(
            comments: oldCommentOnCriterion,
            points: points,
            rating_id: ratingId
        )
        assessmentsSubject.send(assessments)
    }

    func hasAssessmentUserComment(criterionId: String) -> Bool {
        assessmentsSubject.value[criterionId]?.comments?.isNotEmpty == true
    }

    func savedNote(criterionId: String) -> String? { assessmentsSubject.value[criterionId]?.comments }

    /// Updates the comment but leaves the point and rating id intact on the assessment.
    func updateComment(criterionId: String, comment: String?) {
        var assessments = assessmentsSubject.value
        let oldAssessment = assessments[criterionId]
        assessments[criterionId] = APIRubricAssessment(
            comments: comment,
            points: oldAssessment?.points,
            rating_id: oldAssessment?.rating_id ?? APIRubricAssessment.customRatingId
        )
        assessmentsSubject.send(assessments)
    }

    // MARK: - Private Methods

    private func calculateRubricScore(
        onChangeOf assessmentsSubject: CurrentValueSubject<APIRubricAssessmentMap, Never>
    ) {
        assessmentsSubject
            .map { [assignment] in
                var points = 0.0
                for criteria in assignment.rubric ?? [] where !criteria.ignoreForScoring {
                    points += $0[criteria.id]?.points as? Double ?? 0
                }
                return points
            }
            .sink { [weak totalRubricScore] in
                totalRubricScore?.send($0)
            }
            .store(in: &subscriptions)
    }

    private func calculateRubricScoreAvailability(
        onChangeOf assessmentsSubject: CurrentValueSubject<APIRubricAssessmentMap, Never>,
        useRubricForGrading: Bool
    ) {
        assessmentsSubject
            .map {
                guard useRubricForGrading else { return false }
                return $0.contains { _, assessment in
                    assessment.points != nil
                }
            }
            .sink { [weak isRubricScoreAvailable] in
                isRubricScoreAvailable?.send($0)
            }
            .store(in: &subscriptions)
    }

    private func uploadGrades(onChangeOf assessmentsSubject: CurrentValueSubject<APIRubricAssessmentMap, Never>) {
        assessmentsSubject
            .dropFirst(2) // 1st is the initial value, 2nd is the load from the submission
            .sink { [weak self] _ in
                self?.rubricAssessmentDidChange()
            }
            .store(in: &subscriptions)
    }

    private func rubricAssessmentDidChange() {
        if isSaving.value {
            assessmentsChangedDuringUpload = true
        } else {
            uploadRubricAssessments()
        }
    }

    private func uploadRubricAssessments() {
        let sent = assessmentsSubject.value
        if sent.isEmpty || env.currentSession?.uniqueID != personID {
            didFinish()
            return
        }

        env.root.keptForPerson[Self.keptName(assignment: assignment, submission: submission)] = self
        isSaving.send(true)

        GradeSubmission(
            courseID: assignment.courseID,
            assignmentID: assignment.id,
            userID: submission.userID,
            rubricAssessment: sent
        // Strong: the next choices wait for this answer, and the teacher can close the page before it comes.
        ).fetch(environment: env) { [self] _, _, error in performUIUpdate { [self] in
            if error == nil { notesDidArrive(sent) }
            handleUploadFinished(error: error)
        } }
    }

    private func didFinish() {
        let name = Self.keptName(assignment: assignment, submission: submission)
        if env.root.keptForPerson[name] as? RubricGradingInteractorLive === self { env.root.keptForPerson[name] = nil }
        isSaving.send(false)
    }

    /// Here and not on the page, because the page can be closed by now.
    private func notesDidArrive(_ assessments: APIRubricAssessmentMap) {
        guard env.currentSession?.uniqueID == personID else { return }
        for (criterionID, assessment) in assessments {
            guard let note = assessment.comments, note.isNotEmpty else { continue }
            CommentDraft(assignmentID: assignment.id, userID: submission.userID, criterionID: criterionID, env: env)?.didArrive(note)
        }
    }

    private func handleUploadFinished(error: Error?) {
        if assessmentsChangedDuringUpload {
            assessmentsChangedDuringUpload = false
            uploadRubricAssessments()
            return
        }

        didFinish()

        guard let error else { return }
        if page != nil {
            showSaveError.send(error)
        } else if env.currentSession?.uniqueID == personID {
            SchoolTelemetry.seen(.snack, error: error)
            showOnOtherPage(submission.matrixNotSavedLine(assignment: assignment))
        }
    }
}

extension RubricGradingInteractorLive: HoldsUnsentWork {
    /// What waits does not go out after a change of person, and nobody would hear of an error.
    var hasUnsentWork: Bool { isSaving.value }
}

extension Submission {

    /// The teacher can be on the page of another student by now, so the line says whose matrix it is.
    func matrixNotSavedLine(assignment: Assignment) -> String {
        let shown = UserNameModel(submission: self, assignment: assignment)
        let name = shown.isGroup ? displayGroupName : user?.name.split(separator: " ").first.map(String.init)
        guard let name, !assignment.anonymizeStudents else {
            return String(localized: "The rubric for a student was not saved.", bundle: .teacher)
        }
        return String(localized: "The rubric for \(name) was not saved.", bundle: .teacher)
    }
}

#if DEBUG

class RubricGradingInteractorPreview: RubricGradingInteractor {
    let assessments: AnyPublisher<APIRubricAssessmentMap, Never>
    let isSaving = CurrentValueSubject<Bool, Never>(false)
    let showSaveError = PassthroughSubject<Error, Never>()
    let totalRubricScore = CurrentValueSubject<Double, Never>(0)
    let isRubricScoreAvailable = CurrentValueSubject<Bool, Never>(false)
    weak var page: AnyObject?

    let assessmentsSubject = CurrentValueSubject<APIRubricAssessmentMap, Never>([:])

    init() {
        self.assessments = assessmentsSubject.eraseToAnyPublisher()
    }

    func clearRating(criterionId: String) {}
    func selectRating(criterionId: String, points: Double, ratingId: String) {}
    func hasAssessmentUserComment(criterionId: String) -> Bool { false }
    func updateComment(criterionId: String, comment: String?) {}
    func savedNote(criterionId: String) -> String? { nil }

    func with(_ block: (Self) -> Void) -> Self {
        block(self)
        return self
    }
}

#endif
