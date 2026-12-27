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
import Foundation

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
    /// Someone can have changed or removed the matrix since the list of students was loaded.
    func readInBackground()
    /// Sends what a failed save has left on the page. Does nothing if the server has it all, or if it is on its way.
    func sendAgainIfNotSaved()
    /// For a page that goes away. One that opens now must not show choices of which we say that they are not saved.
    func takeBackUnsaved()
    /// The teacher knows now that the choices are not saved. The page then shows what the server has, or the next note would send them too.
    func didReadError()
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
    /// Set if the matrix sets the result. Then a choice and a typed result must arrive in the order in which the teacher made them.
    var line: GradeSender?

    // MARK: - Private Properties

    /// The place in `line` of what has not gone out. A choice takes a new place, because it is newer than all that waits. A note does not.
    private var turn: GradeSender.Turn?
    /// Of the newest step or points, in the order of all choices for this student.
    private var step: GradeSender.ChoiceNumber = 0
    /// Of steps that came back with an error, until the server is read again. It can have them all the same.
    private var refused: (matrix: APIRubricAssessmentMap, step: GradeSender.ChoiceNumber)?
    /// The teacher has tapped a step or typed points, and that has not gone out in a turn of its own. The matrix of the server cannot tell it: it
    /// can have the choice already if only an answer was lost. An older note can take the choice along, and it still counts for its own turn,
    /// because it is newer than what stands between them.
    private var hasNewChoice = false

    /// The choices of one teacher must not go out with the login of the next one.
    private let personID: String?
    /// Choices that wait for the answer to an upload or to a read.
    private var assessmentsChangedDuringUpload = false
    /// The matrix that the server had when we last heard of it. What differs from it is a choice of this teacher that is not saved.
    private var knownAssessments: APIRubricAssessmentMap = [:]
    private var isReading = false
    private var subscriptions = Set<AnyCancellable>()
    private let assignment: Assignment
    /// The numbers and not the hand-in: another page can load that again, and the object here would be gone.
    private let courseID: String
    private let assignmentID: String
    private let userID: String
    private let notSavedLine: String
    /// Modification is only allowed internally to keep logic inside this class. Read-only values are accessible via the `assessments` property.
    private let assessmentsSubject = CurrentValueSubject<APIRubricAssessmentMap, Never>([:])
    private let env: AppEnvironment

    // MARK: - Public Methods

    /// While choices are on their way, a page that opens again gets the same sender. A new one would not know them, and each choice sends the
    /// whole matrix. So an older matrix could arrive last.
    static func sender(assignment: Assignment, submission: Submission, env: AppEnvironment) -> RubricGradingInteractorLive {
        env.root.keptForPerson[keptName(assignmentID: assignment.id, userID: submission.userID)] as? RubricGradingInteractorLive
            ?? RubricGradingInteractorLive(assignment: assignment, submission: submission, env: env)
    }

    private static func keptName(assignmentID: String, userID: String) -> String {
        "matrix/\(assignmentID)/\(userID)"
    }

    private var keptName: String { Self.keptName(assignmentID: assignmentID, userID: userID) }
    private var isSamePerson: Bool { env.currentSession?.uniqueID == personID }
    /// False when the person has changed since the upload began, also if the same one is back: the environment then forgets all that it kept.
    private var isKept: Bool { env.root.keptForPerson[keptName] as? RubricGradingInteractorLive === self }

    /// The phone can have an older matrix than the server. A choice sends the whole matrix, so it must not go out before a read. If the server
    /// does not allow the read, it does not allow the save either: it finds the student in the same way, and who may grade may read, also
    /// with hidden names.
    private var mustReadServer: Bool {
        get { Self.matricesToRead.contains(nameToRead) }
        set { if newValue { Self.matricesToRead.insert(nameToRead) } else { Self.matricesToRead.remove(nameToRead) } }
    }
    private var nameToRead: String { "\(personID ?? "")/\(keptName)" }
    /// Not in the sender, because a page that opens again can have a new one. Not in the environment, because that forgets it when another
    /// account works in the background.
    static var matricesToRead: Set<String> = []

    init(
        assignment: Assignment,
        submission: Submission,
        env: AppEnvironment
    ) {
        self.assignment = assignment
        courseID = assignment.courseID
        assignmentID = assignment.id
        userID = submission.userID
        notSavedLine = submission.matrixNotSavedLine(assignment: assignment)
        self.assessments = assessmentsSubject.removeDuplicates().eraseToAnyPublisher()
        self.env = env
        let personID = env.currentSession?.uniqueID
        self.personID = personID
        showOnOtherPage = { line in
            env.showLineOnTopPage { env.currentSession?.uniqueID == personID ? line : NamelessLine.matrix }
        }

        calculateRubricScore(onChangeOf: assessmentsSubject)
        calculateRubricScoreAvailability(onChangeOf: assessmentsSubject, useRubricForGrading: assignment.useRubricForGrading)

        let loadedAssessments = Self.goingByPoints(
            RubricAssessment.matrix(submissionID: submission.id, in: submission.managedObjectContext ?? env.database.viewContext),
            assignment: assignment
        )
        knownAssessments = loadedAssessments
        assessmentsSubject.send(loadedAssessments)
    }

    /// Clears the grade but keeps the comment on the criterion.
    func clearRating(criterionId: String) {
        var assessments = assessmentsSubject.value
        let assessmentForCriterion = assessments[criterionId]
        assessments[criterionId] = APIRubricAssessment(comments: assessmentForCriterion?.comments)
        change(to: assessments, isStep: true)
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
        change(to: assessments, isStep: true)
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
        change(to: assessments)
    }

    func sendAgainIfNotSaved() {
        let isNotSaved = assessmentsSubject.value.contains { criterionID, mine in
            let known = knownAssessments[criterionID]
            return !Self.isSameRating(mine, known) || !Self.isSameNote(mine, known)
        }
        guard isNotSaved, !isSaving.value else { return }
        change(to: assessmentsSubject.value)
    }

    func takeBackUnsaved() {
        // Without the step, a note that comes now is only a note, and must not change the result.
        hasNewChoice = false
        assessmentsSubject.send(knownAssessments)
    }

    func didReadError() {
        // A newer choice waits or is on its way. It sends the whole matrix, and it says itself how that ends.
        guard !assessmentsChangedDuringUpload, !isSaving.value || isReading else { return }
        takeBackUnsaved()
    }

    // MARK: - Private Methods

    private static func isSameRating(_ mine: APIRubricAssessment, _ other: APIRubricAssessment?) -> Bool {
        mine.points == other?.points && mine.rating_id?.nilIfEmpty == other?.rating_id?.nilIfEmpty
    }

    /// Without the ids of the steps: the server can answer with one that it has found by the points.
    private static func isSameMatrix(_ one: APIRubricAssessmentMap, _ other: APIRubricAssessmentMap) -> Bool {
        Set(one.keys).union(other.keys).allSatisfy {
            one[$0]?.points == other[$0]?.points && one[$0]?.comments?.nilIfEmpty == other[$0]?.comments?.nilIfEmpty
        }
    }

    /// An empty text and none are the same, or a note alone would take away the points of the server.
    private static func isSameNote(_ mine: APIRubricAssessment, _ other: APIRubricAssessment?) -> Bool {
        mine.comments?.nilIfEmpty == other?.comments?.nilIfEmpty
    }

    /// The server gives a criterion that has only a note the id of its step with 0 points. Without points nothing is chosen, so that id goes.
    /// The server gives the points also if the matrix hides them.
    private static func goingByPoints(_ assessments: APIRubricAssessmentMap, assignment: Assignment) -> APIRubricAssessmentMap {
        let steps = (assignment.rubric ?? []).flatMap { $0.ratings ?? [] }
        let emptyStepIDs = Set(steps.filter { $0.points == 0 }.map(\.id))
        return assessments.mapValues {
            guard $0.points == nil, let stepID = $0.rating_id, emptyStepIDs.contains(stepID) else { return $0 }
            return APIRubricAssessment(comments: $0.comments)
        }
    }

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

    /// A choice or a note of the teacher. What comes from the server goes to `assessmentsSubject` alone.
    /// - parameter isStep: True for steps and points, also if they are the same as before: the page has told the sender of the result of the tap.
    private func change(to assessments: APIRubricAssessmentMap, isStep: Bool = false) {
        if isStep {
            hasNewChoice = true
            step = line?.takeNumber() ?? 0
            giveUpTurn()
        }
        turn = turn ?? line?.takeTurn()
        assessmentsSubject.send(assessments)
        // Only now, when all have heard of the choice. If an answer came during that, some would hear of the choice after the newer matrix of
        // the server, and the sum and the squares would be old.
        if isSaving.value {
            assessmentsChangedDuringUpload = true
        } else if isReading {
            // It goes out after the read that already runs.
            assessmentsChangedDuringUpload = true
            env.root.keptForPerson[keptName] = self
            isSaving.send(true)
        } else {
            uploadRubricAssessments()
        }
    }

    func readInBackground() {
        guard !isSaving.value, !isReading, isSamePerson, assignment.hasRubrics else { return }
        readServer()
    }

    private func uploadRubricAssessments() {
        let sent = assessmentsSubject.value
        if sent.isEmpty || !isSamePerson {
            // The step has come to nothing, for example because it was taken back at once. So the result from before it counts again.
            if hasNewChoice { line?.choiceDidFail(step, NSError.internalError()) }
            didFinish()
            // A typed number can come at the moment when another person logs in.
            if !isSamePerson { showOnOtherPage(NamelessLine.matrix) }
            return
        }

        env.root.keptForPerson[keptName] = self
        isSaving.send(true)
        if mustReadServer {
            assessmentsChangedDuringUpload = true
            readServer()
            return
        }

        guard let turn else {
            hasNewChoice = false
            return upload(sent, step: self.step)
        }
        // The next choice takes a turn of its own.
        self.turn = nil
        let newestStep = self.step
        let hasChoice = hasNewChoice || hasNewRating(sent)
        hasNewChoice = false
        turn.use({ [self] in
            Future<Void, Error> { [self] done in
                // The line has to know only that it has ended.
                uploadInLine(sent, step: newestStep, hasChoice: hasChoice) { done(.success(())) }
            }
            .eraseToAnyPublisher()
        }, onLost: { [self] in
            end(error: NSError.internalError())
        })
    }

    /// The server gives the student the sum of the matrix as the result, each time that it gets the matrix. That is right after a choice. But a
    /// note must not take away a result that the teacher has typed, so the app sends that one again. In one request, the matrix would win.
    ///
    /// The same is right for a step that was refused and that goes along with a later note, if the teacher has typed a result after the step.
    private func uploadInLine(
        _ sent: APIRubricAssessmentMap,
        step: GradeSender.ChoiceNumber,
        hasChoice: Bool,
        didEnd: @escaping () -> Void
    ) {
        let isResultNewer = { [self] (step: GradeSender.ChoiceNumber) -> Bool in line?.hasResult(after: step) == true }
        guard !(hasChoice || hasNewRating(sent)) || isResultNewer(step) else { return upload(sent, step: step, didEnd: didEnd) }

        // Now, and not earlier: a result before this one in the line has just arrived, and another teacher can have changed it too.
        readForUpload { [self] answer, error in
            guard isKept else {
                end(error: error ?? NSError.internalError())
                return didEnd()
            }
            guard let answer, error == nil else {
                handleUploadFinished(response: nil, error: error ?? NSError.internalError())
                return didEnd()
            }
            serverHas(answer.rubric_assessment ?? [:])
            let newest = assessmentsSubject.value
            let newestStep = self.step
            let setsResult = (hasNewChoice || hasNewRating(newest)) && !isResultNewer(newestStep)
            upload(newest, step: newestStep, keeping: setsResult ? nil : EnteredResult(answer), didEnd: didEnd)
        }
    }

    private func hasNewRating(_ assessments: APIRubricAssessmentMap) -> Bool {
        assessments.contains { !Self.isSameRating($0.value, knownAssessments[$0.key]) }
    }

    private func readForUpload(_ done: @escaping (APISubmission?, Error?) -> Void) {
        GetSubmission(context: .course(courseID), assignmentID: assignmentID, userID: userID)
            .fetch(environment: env, force: true) { response, _, error in performUIUpdate { done(response, error) } }
    }

    private func gradeToSend(for result: EnteredResult) -> GradeSender.Grade {
        if result.isExcused { return .init(excused: true, grade: nil) }
        return .init(excused: nil, grade: result.gradeToSend(gradingType: assignment.gradingType, pointsPossible: assignment.pointsPossible))
    }

    private func sendAgain(
        _ result: EnteredResult,
        ifNot current: EnteredResult?,
        step: GradeSender.ChoiceNumber,
        didEnd: @escaping () -> Void
    ) {
        guard current != result else { return didEnd() }
        let grade = gradeToSend(for: result)
        // The login of the next person must not send it.
        guard isKept else {
            line?.resultIsLost(grade, step: step, NSError.internalError())
            return didEnd()
        }
        GradeSubmission(courseID: courseID, assignmentID: assignmentID, userID: userID, excused: grade.excused, grade: grade.grade)
            .fetch(environment: env) { [self] _, _, error in performUIUpdate { [self] in
                if let error { line?.resultIsLost(grade, step: step, error) }
                didEnd()
            } }
    }

    /// - parameters:
    ///   - step: The newest one in the matrix.
    ///   - result: The one that the matrix must not change.
    private func upload(
        _ sent: APIRubricAssessmentMap,
        step: GradeSender.ChoiceNumber,
        keeping result: EnteredResult? = nil,
        didEnd: @escaping () -> Void = {}
    ) {
        GradeSubmission(
            courseID: courseID,
            assignmentID: assignmentID,
            userID: userID,
            rubricAssessment: sent,
            matrixSetsResult: assignment.useRubricForGrading
        // Strong: the next choices wait for this answer, and the teacher can close the page before it comes.
        ).fetch(environment: env) { [self] response, _, error in performUIUpdate { [self] in
            if error == nil {
                knownAssessments = sent
                notesDidArrive(sent)
                refused = nil
                if result == nil { line?.choiceDidArrive(step) }
            } else if result == nil {
                refused = (sent, step)
                // If something waits, the choice goes along with that, and it is still a choice.
                hasNewChoice = true
            }
            let finish = { [self] in
                handleUploadFinished(response: response, error: error)
                didEnd()
            }
            guard let result else { return finish() }
            if error == nil {
                sendAgain(result, ifNot: response.map { EnteredResult($0) }, step: step, didEnd: finish)
            } else {
                // Only the answer can be lost, and then the server has the matrix and its sum.
                readForUpload { [self] answer, readError in
                    guard let answer else {
                        line?.resultIsLost(gradeToSend(for: result), step: step, readError ?? NSError.internalError())
                        return finish()
                    }
                    let current = EnteredResult(answer)
                    let isOurs = Self.isSameMatrix(Self.goingByPoints(answer.rubric_assessment ?? [:], assignment: assignment), sent)
                    if isOurs { return sendAgain(result, ifNot: current, step: step, didEnd: finish) }
                    // Ours has not arrived, or another teacher has sent a newer one. So the result can be theirs, and only the teacher can say
                    // which one is right.
                    if current != result {
                        line?.resultIsLost(gradeToSend(for: result), step: step, readError ?? NSError.internalError())
                    }
                    finish()
                }
            }
        } }
    }

    private func giveUpTurn() {
        turn?.giveUp()
        turn = nil
    }

    /// Gets the matrix of the student again, and sends the choices that wait.
    private func readServer() {
        isReading = true
        // If another page of this student sets the mark during this read, the answer here is too old for it.
        let isNeeded = mustReadServer
        GetSubmission(
            context: .course(courseID),
            assignmentID: assignmentID,
            userID: userID
        ).fetch(environment: env, force: true) { [self] response, _, error in performUIUpdate { [self] in
            isReading = false
            // While no choice waits, there is nothing to keep.
            guard isKept || !isSaving.value else { return end(error: nil) }
            guard isSamePerson else { return }
            if let response, error == nil {
                if isNeeded { mustReadServer = false }
                // The server leaves the matrix out if there is none.
                serverHas(response.rubric_assessment ?? [:])
            } else {
                // Also after a read in the background. The matrix on the phone can be as old as the list of students.
                mustReadServer = true
            }
            guard assessmentsChangedDuringUpload else {
                if isSaving.value { didFinish() }
                return
            }
            assessmentsChangedDuringUpload = false
            if mustReadServer {
                didFinish()
                say(error ?? NSError.internalError())
            } else {
                uploadRubricAssessments()
            }
        } }
    }

    /// What the teacher has chosen and what is not saved stays on the page, over the matrix of the server. Points and note count each for
    /// itself: the server replaces the whole matrix, so an old note beside new points would take away the newer note.
    private func serverHas(_ answer: APIRubricAssessmentMap) {
        let assessments = Self.goingByPoints(answer, assignment: assignment)
        // Only the answer was lost, and the steps have set the result. If they changed nothing in the matrix, it cannot show that they arrived.
        if let refused, Self.isSameMatrix(assessments, refused.matrix), !Self.isSameMatrix(knownAssessments, refused.matrix) {
            line?.choiceDidArrive(refused.step)
        }
        let maybeArrived = hasNewChoice ? refused?.matrix ?? [:] : [:]
        refused = nil
        var merged = assessments
        for (criterionID, mine) in assessmentsSubject.value {
            let known = knownAssessments[criterionID]
            let server = assessments[criterionID]
            // A choice came to the server although its answer was lost, and the teacher has gone back to the step from before meanwhile. Then the
            // page is again as `known`, but not the server.
            let isMyOldChoice = maybeArrived[criterionID].map { $0.points == server?.points && $0.points != mine.points } ?? false
            let isMyRating = isMyOldChoice || !Self.isSameRating(mine, known)
            let isMyNote = !Self.isSameNote(mine, known)
            guard isMyRating || isMyNote else { continue }
            let rating = isMyRating ? mine : server
            merged[criterionID] = APIRubricAssessment(
                comments: isMyNote ? mine.comments : server?.comments,
                points: rating?.points,
                rating_id: rating?.rating_id ?? APIRubricAssessment.customRatingId
            )
        }
        knownAssessments = assessments
        notesDidArrive(assessments)
        assessmentsSubject.send(merged)
    }

    private func didFinish() {
        hasNewChoice = false
        giveUpTurn()
        if isKept { env.root.keptForPerson[keptName] = nil }
        isSaving.send(false)
    }

    /// The person has changed. What waits never goes out, or it could cross with the choices of a new page if the same person is back.
    private func end(error: Error?) {
        hasNewChoice = false
        giveUpTurn()
        let isLost = error != nil || assessmentsChangedDuringUpload
        assessmentsChangedDuringUpload = false
        isSaving.send(false)
        // An account that only worked in the background leaves the page open.
        if isLost, isSamePerson, page != nil { showSaveError.send(error ?? NSError.internalError()) }
    }

    /// Here and not on the page, because the page can be closed by now.
    private func notesDidArrive(_ assessments: APIRubricAssessmentMap) {
        guard isSamePerson else { return }
        for (criterionID, assessment) in assessments {
            guard let note = assessment.comments, note.isNotEmpty else { continue }
            CommentDraft(assignmentID: assignmentID, userID: userID, criterionID: criterionID, env: env)?.didArrive(note)
        }
    }

    private func handleUploadFinished(response: APISubmission?, error: Error?) {
        // After an error the server can have the choices all the same, for example when only its answer was lost.
        let isAttemptUnknown = response.map { GradeSubmission.storedAttempt(of: $0, in: env.database.viewContext) == nil } ?? false
        if error != nil || isAttemptUnknown { mustReadServer = true }
        guard isKept else { return end(error: error) }

        if let error, !assessmentsChangedDuringUpload { say(error) }

        if mustReadServer {
            readServer()
        } else if assessmentsChangedDuringUpload {
            assessmentsChangedDuringUpload = false
            uploadRubricAssessments()
        } else {
            didFinish()
        }
    }

    private func say(_ error: Error) {
        line?.choiceDidFail(step, error)
        if page != nil {
            showSaveError.send(error)
        } else if isSamePerson {
            takeBackUnsaved()
            SchoolTelemetry.seen(.snack, error: error)
            showOnOtherPage(notSavedLine)
        }
    }
}

extension RubricGradingInteractorLive: HoldsUnsentWork {
    /// What waits does not go out after a change of person, and nobody would hear of an error.
    var hasUnsentWork: Bool { isSaving.value }
}

/// Where the teacher must not know the name, or where another person has logged in by now.
enum NamelessLine {
    static var matrix: String { String(localized: "The rubric for a student was not saved.", bundle: .teacher) }
    static var grade: String { String(localized: "The grade for a student was not saved.", bundle: .teacher) }
}

extension Submission {

    /// The teacher can be on the page of another student by now, so the line says whose matrix it is.
    func matrixNotSavedLine(assignment: Assignment) -> String {
        guard let name = nameInALine(assignment: assignment) else { return NamelessLine.matrix }
        return String(localized: "The rubric for \(name) was not saved.", bundle: .teacher)
    }

    func gradeNotSavedLine(assignment: Assignment) -> String {
        guard let name = nameInALine(assignment: assignment) else { return NamelessLine.grade }
        return String(localized: "The grade for \(name) was not saved.", bundle: .teacher)
    }

    /// The one that stands at the top of the page of the student. Nil if the teacher must not know it.
    private func nameInALine(assignment: Assignment) -> String? {
        guard !assignment.anonymizeStudents else { return nil }
        return UserNameModel(submission: self, assignment: assignment).isGroup ? displayGroupName : user?.displayName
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
    func readInBackground() {}
    func sendAgainIfNotSaved() {}
    func takeBackUnsaved() {}
    func didReadError() {}

    func with(_ block: (Self) -> Void) -> Self {
        block(self)
        return self
    }
}

#endif
