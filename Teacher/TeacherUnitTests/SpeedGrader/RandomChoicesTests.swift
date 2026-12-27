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

import Combine
@testable import Core
import Foundation
@testable import Teacher
import TestsFoundation
import XCTest

/// Many short plays: a teacher makes choices for two students in a random order, and a small copy of the server saves them, refuses them or loses
/// its answer. The answers arrive in any order. No play waits on a clock.
///
/// The rules, each time that nothing is on its way:
/// - The phone shows the result of the server, also in the field, or the teacher was told that it does not.
/// - The server has the newest step, result or "Excused" of the teacher, or a message about that kind of choice came after it. A step that was
///   taken back leaves the result as it is, and a note never changes it.
/// - No choice ever goes to another student.
///
/// Every second play is a task whose matrix does not set the result.
///
/// Known and left as it is, because it needs five failures in one play (seed 127283): a step is refused. "Excused" after it arrives, but its answer
/// is lost, and only a read shows it. A note takes the old step along, the server sets its sum, and that answer is lost too. The step is taken away,
/// and the next read is refused. The teacher hears that the matrix is not saved, but the page shows "Excused" and the server has the sum.
///
/// Left out: another person who logs in, a new hand-in, a group, the text of the notes on the page, and a typed text that is not sent yet.
final class RandomChoicesTests: TeacherTestCase {

    private static let playCount: UInt64 = 5000

    private var withResult: Assignment!
    private var withoutResult: Assignment!

    override func setUp() {
        super.setUp()
        withResult = makeAssignment(id: "7", matrixSetsResult: true)
        withoutResult = makeAssignment(id: "8", matrixSetsResult: false)
    }

    override func tearDown() {
        withResult = nil
        withoutResult = nil
        RubricGradingInteractorLive.matricesToRead = []
        super.tearDown()
    }

    func test_randomChoices_shouldEndWithTheResultOfTheServerOrWithAMessage() {
        var statusAfterRefusalCount = 0
        for seed in 1...Self.playCount {
            let play = RandomPlay(seed: seed, assignment: seed.isMultiple(of: 2) ? withoutResult : withResult, env: environment)
            play.run()
            if play.hadStatusAfterRefusal { statusAfterRefusalCount += 1 }
            guard play.faults.isEmpty else {
                return XCTFail("Seed \(seed): \(play.faults.joined(separator: ", "))\n\(play.log.joined(separator: "\n"))")
            }
        }
        // The message went away in this order once, so the plays must have it.
        XCTAssertGreaterThan(statusAfterRefusalCount, 0)
    }

    func test_status_whenItArrivesAfterTheRefusalOfTheResultBeforeIt_shouldLeaveTheMessage() {
        let play = RandomPlay(seed: 1, assignment: withResult, env: environment, isEmpty: true)

        play.choose(.result)
        play.choose(.lateStatus)
        play.serveResult(.refused)
        play.finish(.saved)

        XCTAssertEqual(play.faults, [], play.log.joined(separator: "\n"))
        XCTAssertEqual(play.hadStatusAfterRefusal, true)
        XCTAssertNotNil(play.message)
    }

    func test_step_whenItIsTakenAwayBeforeItGoesOut_shouldOfferTheRefusedResultAgain() {
        // The page still reads the server, so the step waits.
        let play = RandomPlay(seed: 1, assignment: withResult, env: environment, isEmpty: true)

        play.choose(.result)
        play.serveResult(.refused)
        play.choose(.step, criterionID: "c1")
        XCTAssertNil(play.message)
        play.choose(.noStep, criterionID: "c1")
        play.finish(.saved)

        XCTAssertEqual(play.faults, [], play.log.joined(separator: "\n"))
        XCTAssertNotNil(play.message)
    }

    // MARK: - Private helpers

    private func makeAssignment(id: ID, matrixSetsResult: Bool) -> Assignment {
        .make(
            from: .make(
                course_id: "1",
                id: id,
                rubric: [.make(id: "c1", points: 10), .make(id: "c2", points: 10)],
                use_rubric_for_grading: matrixSetsResult
            ),
            in: databaseClient
        )
    }
}

/// The same numbers for the same seed, on each computer.
private struct Dice: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var number = state
        number = (number ^ (number >> 30)) &* 0xBF58476D1CE4E5B9
        number = (number ^ (number >> 27)) &* 0x94D049BB133111EB
        return number ^ (number >> 31)
    }
}

private final class RandomPlay {

    enum Choice: CaseIterable {
        case step, noStep, note, result, noResult, excused, excusedInMenu, lateStatus, read, tryAgain, otherStudent
    }

    enum End {
        case saved, refused
        /// The server has it, and the phone sees an error.
        case lost
    }

    private enum Door {
        case grade, read, lateStatus, excusedStatus
    }

    /// Of a choice, and of a message about it.
    private enum Kind {
        case matrix, result, status, otherStatus
    }

    /// What the server must have because of the newest choice, or because no choice may change it.
    private struct Wish {
        let kind: Kind
        /// The page of another student cannot name a status, so its line about the result counts for "Excused" too.
        func isAbout(_ message: Kind) -> Bool { message == kind || (kind == .status && message == .result) }
        let isMet: (Work) -> Bool
        /// Of a step: the one from before counts again if the step is taken back. An array, because a struct cannot hold itself.
        var before: [Wish] = []
        /// A step was taken away. That comes to nothing if the server never had one.
        var canBeNothing = false
        /// The teacher has read that the step is not saved, and it is gone from the page.
        var isTakenBack = false
        /// For a step that was taken back: only the answer can be lost.
        var hasArrived: (Work) -> Bool = { _ in false }
        var isTold = false

        /// What counts if no step is left, also none from before.
        var beforeAllSteps: Wish? {
            guard canBeNothing else { return nil }
            var wish = before.first
            while wish?.kind == .matrix { wish = wish?.before.first }
            return wish
        }

        mutating func hear(_ message: Kind) {
            if isAbout(message) { isTold = true }
            for index in before.indices { before[index].hear(message) }
        }
    }

    /// What the server has.
    private struct Work {
        var matrix: APIRubricAssessmentMap = [:]
        var score: Double?
        var isExcused = false
        var isResultFromMatrix = false
    }

    private final class Page {
        /// The sender and the matrix hold their page weakly.
        let mark = NSObject()
        let sender: GradeSender
        let interactor: RubricGradingInteractorLive
        let grades: SpeedGraderSubmissionGradesViewModel
        var field = GradeInputText(text: "")
        /// What the field has last heard of.
        var fieldNews = (saved: "", choiceCount: 0)
        var isQuestionOpen = false
        var subscriptions = Set<AnyCancellable>()

        init(sender: GradeSender, interactor: RubricGradingInteractorLive, grades: SpeedGraderSubmissionGradesViewModel) {
            self.sender = sender
            self.interactor = interactor
            self.grades = grades
        }
    }

    private(set) var log: [String] = []
    private(set) var faults: [String] = []
    /// A result was on its way when the teacher chose "late". It was refused, and the status arrived after that.
    private(set) var hadStatusAfterRefusal = false
    /// In the drawer of the page that is open.
    var message: String? { page.grades.gradeNotSavedMessage }

    private var dice: Dice
    private let trouble: Double
    private let assignment: Assignment
    private let env: AppEnvironment
    private let students: [String]
    private var submissions: [String: Submission] = [:]
    private var work: [String: Work] = [:]
    private var pages: [String: Page] = [:]
    private var shown: String
    private var page: Page { pages[shown]! }
    /// A message has said that the newest choice was not saved, and since then the phone did not have what the server has.
    private var told = Set<String>()
    private var resultWishes: [String: Wish] = [:]
    private var stepWishes: [String: Wish] = [:]
    private var noteCount = 0

    private var doors: [(student: String, door: Door, mock: APIMock)] = []
    /// One for all students, as on the server. `APIMock` could not tell them apart: it knows a GraphQL question only by its outer values, and
    /// the student and the status stand inside `input`.
    private let statusDoor: APIMock
    private var answers: [ObjectIdentifier: (data: Data?, error: Error?)] = [:]
    private var names: [ObjectIdentifier: String] = [:]
    private var isStatusBehindResult = false
    private var wasResultBeforeStatusRefused = false

    // MARK: - Play

    init(seed: UInt64, assignment: Assignment, env: AppEnvironment, isEmpty: Bool = false) {
        dice = Dice(state: seed)
        trouble = [0.1, 0.35, 0.6].randomElement(using: &dice) ?? 0
        self.assignment = assignment
        self.env = env
        students = ["\(seed)a", "\(seed)b"]
        shown = students[0]
        API.resetMocks()
        statusDoor = env.api.mock(withData: UpdateSubmissionGradeStatusRequest(submissionId: "")) { _ in (nil, nil, nil) }
        statusDoor.suspend()
        for student in students {
            var start = Work()
            if !isEmpty, Bool.random(using: &dice) { start.score = number(for: student) }
            work[student] = start
            keepResult(of: student)
            submissions[student] = Submission.make(from: answer(for: student), in: env.database.viewContext)
            addDoors(for: student)
        }
        open(shown)
    }

    func run() {
        // A pool for each step, as in the app: a page that has closed must be gone at the next step, and not at the end of all plays.
        for _ in 0..<Int.random(in: 4...16, using: &dice) where faults.isEmpty {
            autoreleasepool { choose() }
            for _ in 0..<Int.random(in: 0...5, using: &dice) { autoreleasepool { moveOneRequest() } }
            check()
        }
        finish()
        // Each play leaves the store empty, or the plays get slower and slower.
        let context = env.database.viewContext
        RubricAssessment.deleteMatrices(missingIn: students.map { answer(for: $0, hasMatrix: false) }, in: context)
        context.delete(Array(submissions.values))
        let answerTimes: [TTL] = context.fetch()
        context.delete(answerTimes)
    }

    /// - parameter end: Nil if the dice decides.
    func finish(_ end: End? = nil) {
        var count = 0
        while faults.isEmpty, !waiting.isEmpty || page.isQuestionOpen {
            count += 1
            if count > 2000 { faults.append("The requests have no end") }
            autoreleasepool { waiting.isEmpty ? choose() : moveOneRequest(end) }
        }
        check()
    }

    private func check() {
        if statusDoor.queue.contains(where: { status(in: $0) == nil }) { faults.append("A status is for nobody") }
        guard faults.isEmpty, waiting.isEmpty, !page.isQuestionOpen else { return }
        for student in students {
            if let page = pages[student], page.sender.hasUnsentWork || page.interactor.isSaving.value {
                faults.append("Something for \(student) stands still")
            }
            let isInDrawer = student == shown && message != nil
            if !isRight(student), let wish = resultWishes[student], wishBeforeAllSteps(wish, student)?.isTold == true { told.insert(student) }
            if !isRight(student), !told.contains(student), !isInDrawer {
                faults.append("\(student): the phone shows \(textOnPhone(student)), the server has \(textOnServer(student)), and nothing says so")
            }
            if let wish = resultWishes[student], !isKept(wish, student, isInDrawer: isInDrawer) {
                faults.append("\(student): the server has \(textOnServer(student)), and that is not the newest choice, and nothing says so")
            }
            if let wish = stepWishes[student], !isMet(wish, student), !wish.isTold {
                faults.append("\(student): the server does not have the newest step, and nothing says so")
            }
            // The teacher knows how it ended. Until the next choice nothing may change that.
            keepResult(of: student)
        }
    }

    private func isMet(_ wish: Wish, _ student: String) -> Bool { work[student].map(wish.isMet) ?? false }

    private func isKept(_ wish: Wish, _ student: String, isInDrawer: Bool) -> Bool {
        if wish.isTakenBack, let before = wish.before.first {
            return work[student].map(wish.hasArrived) == true || isKept(before, student, isInDrawer: isInDrawer)
        }
        if isMet(wish, student) || wish.isTold || (isInDrawer && wish.kind != .matrix) { return true }
        return wishBeforeAllSteps(wish, student).map { isKept($0, student, isInDrawer: isInDrawer) } ?? false
    }

    private func wishBeforeAllSteps(_ wish: Wish, _ student: String) -> Wish? {
        work[student]?.matrix.values.contains { $0.points != nil } == true ? nil : wish.beforeAllSteps
    }

    /// No choice of the teacher counts any more, so nothing may change it.
    private func keepResult(of student: String) {
        let text = textOnServer(student)
        resultWishes[student] = Wish(kind: .result) { [weak self] in self?.text($0) == text }
    }

    private func wish(_ text: String, _ kind: Kind = .result) {
        resultWishes[shown] = Wish(kind: kind) { [weak self] in self?.text($0) == text }
        told.remove(shown)
    }

    private func wishAgain() {
        guard page.sender.state.value == .failure, let grade = page.sender.unsavedGrade else { return }
        wish(text(Double(grade.grade ?? ""), isExcused: grade.excused == true))
    }

    private func pointsOnPage(_ criterionID: String) -> Double? {
        var matrix: APIRubricAssessmentMap = [:]
        page.interactor.assessments.sink { matrix = $0 }.cancel()
        return matrix[criterionID]?.points
    }

    private func wishStep(_ points: Double?, _ criterionID: String) {
        stepWishes[shown] = Wish(kind: .matrix) { $0.matrix[criterionID]?.points == points }
        guard assignment.useRubricForGrading else { return }
        resultWishes[shown] = Wish(
            kind: .matrix,
            isMet: { $0.matrix[criterionID]?.points == points && !$0.isExcused && $0.score == Self.sum($0.matrix) },
            before: resultWishes[shown].map { [$0] } ?? [],
            canBeNothing: points == nil,
            hasArrived: { $0.matrix[criterionID]?.points == points && (points != nil || $0.isResultFromMatrix) }
        )
        told.remove(shown)
    }

    private func stepIsTakenBack(_ student: String) {
        stepWishes[student] = nil
        if resultWishes[student]?.kind == .matrix { resultWishes[student]?.isTakenBack = true }
    }

    private func isRight(_ student: String) -> Bool { textOnPhone(student) == textOnServer(student) }

    private func textOnPhone(_ student: String) -> String {
        let submission = submissions[student]
        let stored = text(submission?.enteredScore, isExcused: submission?.excused == true)
        // A student who is not on the screen has no field.
        guard student == shown, page.field.text != storedText(student) else { return stored }
        return "\(page.field.text) in the field and \(stored) stored"
    }

    /// As the field writes it.
    private func storedText(_ student: String) -> String {
        guard let submission = submissions[student], !submission.excused, let score = submission.enteredScore else { return "" }
        return String(Int(score))
    }

    /// As SwiftUI does it after each change.
    private func updateField() {
        let saved = page.grades.unsavedText(inputType: .points) ?? storedText(shown)
        if saved != page.fieldNews.saved { page.field.savedTextDidChange(to: saved) }
        let choiceCount = page.grades.otherChoiceCount
        if choiceCount != page.fieldNews.choiceCount { page.field.forget(saved: saved, choiceCount: choiceCount) }
        page.fieldNews = (saved, choiceCount)
    }

    private func type(_ text: String) {
        page.field.begin(text: page.field.text, saved: page.fieldNews.saved, choiceCount: page.fieldNews.choiceCount)
        page.field.text = text
        if let changed = page.field.end(saved: page.fieldNews.saved) {
            page.grades.setGradeFromTextField(changed, inputType: .points)
        } else {
            page.grades.sendTextAgainIfNotSaved(page.field.text, inputType: .points)
        }
    }

    private func textOnServer(_ student: String) -> String { work[student].map { text($0) } ?? "" }

    private func text(_ work: Work) -> String { text(work.score, isExcused: work.isExcused) }

    private func text(_ score: Double?, isExcused: Bool) -> String { isExcused ? "excused" : score.map { "\($0)" } ?? "nothing" }

    // MARK: - Teacher

    private func choose() {
        guard !page.isQuestionOpen else {
            page.isQuestionOpen = false
            log.append("\(shown) OK")
            page.interactor.didReadError()
            stepIsTakenBack(shown)
            return updateField()
        }
        choose(Choice.allCases.randomElement(using: &dice) ?? .read)
    }

    /// - parameter criterionID: Nil if the dice decides.
    func choose(_ choice: Choice, criterionID: String? = nil) {
        defer { updateField() }
        let student = shown
        let page = page
        let criterionID = criterionID ?? (Bool.random(using: &dice) ? "c1" : "c2")
        log.append("\(student) \(choice)")
        switch choice {
        case .step:
            // As the page does it: all hear of the tap before the matrix goes out.
            let points = number(for: student)
            // The page offers no step that stands there already.
            guard points != pointsOnPage(criterionID) else { return }
            wishStep(points, criterionID)
            if assignment.useRubricForGrading { page.grades.didChooseElsewhere() }
            page.interactor.selectRating(criterionId: criterionID, points: points, ratingId: APIRubricAssessment.customRatingId)
        case .noStep:
            guard pointsOnPage(criterionID) != nil else { return }
            wishStep(nil, criterionID)
            if assignment.useRubricForGrading { page.grades.didChooseElsewhere() }
            page.interactor.clearRating(criterionId: criterionID)
        case .note:
            noteCount += 1
            page.interactor.updateComment(criterionId: criterionID, comment: "\(student) note \(noteCount)")
        case .result:
            let points = number(for: student)
            if String(Int(points)) != page.field.text {
                wish("\(points)")
            } else if page.sender.unsavedGrade?.grade == String(points) {
                // The same text is no new choice, but it sends one that was not saved again.
                wishAgain()
            }
            type(String(Int(points)))
        case .noResult:
            wish("nothing")
            page.grades.removeGrade()
        case .excused:
            wish("excused")
            page.grades.excuseStudent()
        case .excusedInMenu:
            wish("excused", .status)
            page.grades.didChooseElsewhere()
            sendStatus("excused", isExcused: true)
        case .lateStatus:
            isStatusBehindResult = waiting.contains { $0.student == student && $0.door == .grade }
            wasResultBeforeStatusRefused = false
            sendStatus("late", isExcused: false)
        case .read:
            GetSubmission(context: .course("1"), assignmentID: assignment.id, userID: student).fetch(environment: env, force: true)
        case .tryAgain:
            wishAgain()
            page.grades.gradeSavingRetryTapped()
        case .otherStudent:
            page.grades.didLeave(hasUnreadError: false)
            page.sender.didLeave(page.mark)
            // The page beside the new one can stay or go.
            if Bool.random(using: &dice) { pages[student] = nil }
            open(students.first { $0 != student } ?? student)
        }
    }

    private func sendStatus(_ id: String, isExcused: Bool) {
        let student = shown
        let update = UpdateSubmissionGradeStatus(
            courseId: "1",
            submissionId: submissionID(student),
            assignmentId: assignment.id,
            userId: student,
            customGradeStatusId: nil,
            latePolicyStatus: id
        )
        page.sender.run(saysError: isExcused) { [env] in update.fetchWithFuture(environment: env).mapToVoid().eraseToAnyPublisher() }
            .sink(receiveCompletion: { [weak self] in
                if case .failure = $0 { self?.tell(student, isExcused ? .status : .otherStatus) }
            }, receiveValue: { _ in })
            .store(in: &page.subscriptions)
    }

    private func open(_ student: String) {
        shown = student
        let page = pages[student] ?? makePage(for: student)
        pages[student] = page
        page.sender.didShow(page.mark)
        page.grades.didShow()
        page.interactor.readInBackground()
        page.field = GradeInputText(text: page.grades.unsavedText(inputType: .points) ?? storedText(student))
        page.fieldNews = (page.field.text, page.grades.otherChoiceCount)
    }

    /// As `SpeedGraderAssembly` does it, but nothing waits for the main queue.
    private func makePage(for student: String) -> Page {
        let submission = submissions[student]!
        let name = "result/\(assignment.id)/\(student)"
        let sender = env.keptForPerson[name] as? GradeSender ?? GradeSender(
            place: .init(env: env, name: name),
            save: { [env, assignment] in
                GradeSubmission(courseID: "1", assignmentID: assignment.id, userID: student, excused: $0.excused, grade: $0.grade)
                    .fetchWithFuture(environment: env)
                    .mapToVoid()
                    .eraseToAnyPublisher()
            },
            sayOnOtherPage: { [weak self] _ in self?.tell(student, .result) },
            scheduler: .immediate
        )
        let interactor = RubricGradingInteractorLive.sender(assignment: assignment, submission: submission, env: env)
        interactor.line = assignment.useRubricForGrading ? sender : nil
        interactor.showOnOtherPage = { [weak self] _ in
            self?.tell(student, .matrix)
            self?.stepIsTakenBack(student)
        }
        let page = Page(
            sender: sender,
            interactor: interactor,
            grades: .init(
                assignment: assignment,
                submission: submission,
                gradeInteractor: GradeInteractorMock(),
                sender: sender,
                mainScheduler: .immediate
            )
        )
        interactor.page = page.mark
        interactor.showSaveError
            .sink { [weak self, weak page] _ in
                guard let self, let page, page.interactor.page === page.mark else { return }
                tell(student, .matrix)
                // A page beside the one on the screen asks nothing.
                guard shown != student else { return page.isQuestionOpen = true }
                page.interactor.takeBackUnsaved()
                stepIsTakenBack(student)
            }
            .store(in: &page.subscriptions)
        return page
    }

    private func tell(_ student: String, _ kind: Kind) {
        log.append("  \(student) is told: \(kind) not saved")
        stepWishes[student]?.hear(kind)
        resultWishes[student]?.hear(kind)
        if resultWishes[student]?.isTold == true { told.insert(student) }
    }

    /// Those of the second student are over 1000, so that they are known on the server.
    private func number(for student: String) -> Double {
        Double(Int.random(in: 1...9, using: &dice)) + (student == students[0] ? 0 : 1000)
    }

    // MARK: - Server

    private func submissionID(_ student: String) -> String { "s\(student)" }

    private func addDoors(for student: String) {
        let grade = PutSubmissionGradeRequest(courseID: "1", assignmentID: assignment.id, userID: student)
        let read = GetSubmission(context: .course("1"), assignmentID: assignment.id, userID: student).request
        let new: [(Door, APIMock)] = [
            (.grade, env.api.mock(withData: grade) { _ in (nil, nil, nil) }),
            (.read, env.api.mock(withData: read) { _ in (nil, nil, nil) })
        ]
        for (door, mock) in new {
            mock.suspend()
            doors.append((student, door, mock))
        }
    }

    private struct StatusBody: Decodable {
        let variables: UpdateSubmissionGradeStatusRequest.Variables
    }

    /// - returns: Nil if the student or the status is unknown.
    private func status(in task: MockAPITask) -> (student: String, door: Door)? {
        guard let body = task.request.httpBody,
              let input = try? APIJSONDecoder().decode(StatusBody.self, from: body).variables.input,
              let student = students.first(where: { submissionID($0) == input.submissionId })
        else { return nil }
        switch input.latePolicyStatus {
        case "late": return (student, .lateStatus)
        case "excused": return (student, .excusedStatus)
        default: return nil
        }
    }

    private typealias Question = (student: String, door: Door, mock: APIMock, task: MockAPITask)

    private var waiting: [Question] {
        var questions: [Question] = []
        for student in students {
            for door in doors where door.student == student {
                questions += door.mock.queue.map { (student, door.door, door.mock, $0) }
            }
            for task in statusDoor.queue {
                guard let status = status(in: task), status.student == student else { continue }
                questions.append((student, status.door, statusDoor, task))
            }
        }
        return questions
    }

    private func moveOneRequest(_ end: End? = nil) {
        guard let next = waiting.randomElement(using: &dice) else { return }
        guard answers[ObjectIdentifier(next.task)] == nil else { return deliver(next.task, of: next.student, next.door, next.mock) }
        // The server takes the questions at one door in their order. Else nobody could know which answer is the newer one.
        let first = waiting.first { $0.student == next.student && $0.mock === next.mock && answers[ObjectIdentifier($0.task)] == nil } ?? next
        let hasTrouble = Double.random(in: 0..<1, using: &dice) < trouble
        let isLost = Bool.random(using: &dice)
        serve(first.task, of: first.student, first.door, end ?? (hasTrouble ? isLost ? .lost : .refused : .saved))
    }

    /// For a play that is written down: a result that is not served yet.
    func serveResult(_ end: End) {
        guard let next = waiting.first(where: { $0.door == .grade && answers[ObjectIdentifier($0.task)] == nil }) else { return }
        serve(next.task, of: next.student, next.door, end)
        deliver(next.task, of: next.student, next.door, next.mock)
    }

    private func serve(_ task: MockAPITask, of student: String, _ door: Door, _ end: End) {
        var data: Data?
        var name = "\(door)"
        switch door {
        case .grade:
            let body = task.request.httpBody.flatMap { try? APIJSONDecoder().decode(PutSubmissionGradeRequest.Body.self, from: $0) }
            checkOwner(of: body, student)
            name = body?.rubric_assessment.map { "matrix \($0.mapValues { $0.points ?? -1 })" }
                ?? "result \(body?.submission?.posted_grade ?? "excused")"
            if end != .refused { save(body, of: student) }
            data = try? APIJSONEncoder().encode(answer(for: student, hasMatrix: false))
        case .read:
            data = try? APIJSONEncoder().encode(answer(for: student))
        case .excusedStatus:
            if end != .refused {
                work[student]?.isExcused = true
                work[student]?.score = nil
                work[student]?.isResultFromMatrix = false
            }
        case .lateStatus:
            break
        }
        answers[ObjectIdentifier(task)] = end == .saved ? (data, nil) : (nil, NSError.internalError())
        names[ObjectIdentifier(task)] = name
        log.append("  server: \(student) \(name) \(end), it has \(textOnServer(student))")
    }

    private func deliver(_ task: MockAPITask, of student: String, _ door: Door, _ mock: APIMock) {
        let id = ObjectIdentifier(task)
        guard let answer = answers.removeValue(forKey: id) else { return }
        mock.queue.removeAll { $0 === task }
        log.append("  arrives: \(student) \(names.removeValue(forKey: id) ?? "")\(answer.error == nil ? "" : ", with an error")")
        if door == .grade, isStatusBehindResult, answer.error != nil { wasResultBeforeStatusRefused = true }
        if door == .lateStatus, wasResultBeforeStatusRefused, answer.error == nil { hadStatusAfterRefusal = true }
        task.callback?(answer.data, nil, answer.error)
        updateField()
        // Without a result in the answer it can be right by chance, and the message still counts. Also between a note and the result that is sent
        // again after it.
        guard !waiting.contains(where: { $0.student == student && $0.door == .grade }) else { return }
        if answer.error == nil, answer.data != nil, isRight(student), resultWishes[student].map({ isMet($0, student) }) == true {
            told.remove(student)
            resultWishes[student]?.isTold = false
        }
    }

    private func save(_ body: PutSubmissionGradeRequest.Body?, of student: String) {
        if let matrix = body?.rubric_assessment {
            work[student]?.matrix = matrix
            guard assignment.useRubricForGrading else { return }
            // Each matrix sets the result, also one that has only a new note.
            work[student]?.isExcused = false
            work[student]?.score = Self.sum(matrix)
            work[student]?.isResultFromMatrix = true
        } else {
            work[student]?.isExcused = body?.submission?.excuse == true
            work[student]?.score = Double(body?.submission?.posted_grade ?? "")
            work[student]?.isResultFromMatrix = false
        }
    }

    private static func sum(_ matrix: APIRubricAssessmentMap) -> Double? {
        let points = matrix.values.compactMap(\.points)
        return points.isEmpty ? nil : points.reduce(0, +)
    }

    private func checkOwner(of body: PutSubmissionGradeRequest.Body?, _ student: String) {
        let matrix = body?.rubric_assessment ?? [:]
        let numbers = matrix.values.compactMap(\.points) + [Double(body?.submission?.posted_grade ?? "")].compactMap { $0 }
        let notes = matrix.values.compactMap(\.comments).filter { !$0.isEmpty }
        let isOwn = numbers.allSatisfy { ($0 > 1000) == (student == students[1]) } && notes.allSatisfy { $0.hasPrefix("\(student) ") }
        if !isOwn { faults.append("\(student) gets a choice for another student") }
    }

    private func answer(for student: String, hasMatrix: Bool = true) -> APISubmission {
        let work = work[student] ?? Work()
        return .make(
            assignment_id: assignment.id,
            attempt: 1,
            entered_grade: work.score.map { "\($0)" },
            entered_score: work.score,
            excused: work.isExcused,
            id: submissionID(student),
            rubric_assessment: hasMatrix && !work.matrix.isEmpty ? work.matrix : nil,
            user_id: student
        )
    }
}
