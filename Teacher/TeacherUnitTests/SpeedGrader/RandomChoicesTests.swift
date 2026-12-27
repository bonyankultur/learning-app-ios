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
/// The rule, each time that nothing is on its way: the phone shows the result of the server, also in the field, or the teacher was told that it does
/// not. And no choice ever goes to another student.
///
/// Left out: another person who logs in, a new hand-in, a group, the text of the notes on the page, and a typed text that is not sent yet.
final class RandomChoicesTests: TeacherTestCase {

    private static let playCount: UInt64 = 1500

    private var assignment: Assignment!

    override func setUp() {
        super.setUp()
        assignment = Assignment.make(
            from: .make(
                course_id: "1",
                id: "7",
                rubric: [.make(id: "c1", points: 10), .make(id: "c2", points: 10)],
                use_rubric_for_grading: true
            ),
            in: databaseClient
        )
    }

    override func tearDown() {
        assignment = nil
        RubricGradingInteractorLive.matricesToRead = []
        super.tearDown()
    }

    func test_randomChoices_shouldEndWithTheResultOfTheServerOrWithAMessage() {
        var statusAfterRefusalCount = 0
        for seed in 1...Self.playCount {
            let play = RandomPlay(seed: seed, assignment: assignment, env: environment)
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
        let play = RandomPlay(seed: 1, assignment: assignment, env: environment, isEmpty: true)

        play.choose(.result)
        play.choose(.lateStatus)
        play.serveResult(.refused)
        play.finish(.saved)

        XCTAssertEqual(play.faults, [], play.log.joined(separator: "\n"))
        XCTAssertEqual(play.hadStatusAfterRefusal, true)
        XCTAssertNotNil(play.message)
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

    /// What the server has.
    private struct Work {
        var matrix: APIRubricAssessmentMap = [:]
        var score: Double?
        var isExcused = false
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
    /// A message has said that something was not saved, and since then the phone did not have what the server has.
    private var told = Set<String>()
    private var noteCount = 0

    private var doors: [(student: String, door: Door, mock: APIMock)] = []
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
        for student in students {
            var start = Work()
            if !isEmpty, Bool.random(using: &dice) { start.score = number(for: student) }
            work[student] = start
            submissions[student] = Submission.make(from: answer(for: student), in: env.database.viewContext)
            addDoors(for: student)
        }
        open(shown)
    }

    func run() {
        for _ in 0..<Int.random(in: 4...16, using: &dice) where faults.isEmpty {
            choose()
            for _ in 0..<Int.random(in: 0...5, using: &dice) { moveOneRequest() }
            check()
        }
        finish()
        env.database.viewContext.delete(Array(submissions.values))
    }

    /// - parameter end: Nil if the dice decides.
    func finish(_ end: End? = nil) {
        var count = 0
        while faults.isEmpty, !waiting.isEmpty || page.isQuestionOpen {
            count += 1
            if count > 2000 { faults.append("The requests have no end") }
            if waiting.isEmpty { choose() } else { moveOneRequest(end) }
        }
        check()
    }

    private func check() {
        guard faults.isEmpty, waiting.isEmpty, !page.isQuestionOpen else { return }
        for student in students {
            if let page = pages[student], page.sender.hasUnsentWork || page.interactor.isSaving.value {
                faults.append("Something for \(student) stands still")
            }
            guard !isRight(student), !told.contains(student), student != shown || message == nil else { continue }
            faults.append("\(student): the phone shows \(textOnPhone(student)), the server has \(textOnServer(student)), and nothing says so")
        }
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

    private func textOnServer(_ student: String) -> String {
        text(work[student]?.score, isExcused: work[student]?.isExcused == true)
    }

    private func text(_ score: Double?, isExcused: Bool) -> String { isExcused ? "excused" : score.map { "\($0)" } ?? "nothing" }

    // MARK: - Teacher

    private func choose() {
        guard !page.isQuestionOpen else {
            page.isQuestionOpen = false
            log.append("\(shown) OK")
            page.interactor.didReadError()
            return updateField()
        }
        choose(Choice.allCases.randomElement(using: &dice) ?? .read)
    }

    func choose(_ choice: Choice) {
        defer { updateField() }
        let student = shown
        let page = page
        let criterionID = Bool.random(using: &dice) ? "c1" : "c2"
        log.append("\(student) \(choice)")
        switch choice {
        case .step:
            // As the page does it: all hear of the tap before the matrix goes out.
            page.grades.didChooseElsewhere()
            page.interactor.selectRating(criterionId: criterionID, points: number(for: student), ratingId: APIRubricAssessment.customRatingId)
        case .noStep:
            page.grades.didChooseElsewhere()
            page.interactor.clearRating(criterionId: criterionID)
        case .note:
            noteCount += 1
            page.interactor.updateComment(criterionId: criterionID, comment: "\(student) note \(noteCount)")
        case .result:
            type(String(Int(number(for: student))))
        case .noResult:
            page.grades.removeGrade()
        case .excused:
            page.grades.excuseStudent()
        case .excusedInMenu:
            page.grades.didChooseElsewhere()
            sendStatus("excused", isExcused: true)
        case .lateStatus:
            isStatusBehindResult = waiting.contains { $0.student == student && $0.door == .grade }
            wasResultBeforeStatusRefused = false
            sendStatus("late", isExcused: false)
        case .read:
            GetSubmission(context: .course("1"), assignmentID: "7", userID: student).fetch(environment: env, force: true)
        case .tryAgain:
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
            assignmentId: "7",
            userId: student,
            customGradeStatusId: nil,
            latePolicyStatus: id
        )
        page.sender.run(saysError: isExcused) { [env] in update.fetchWithFuture(environment: env).mapToVoid().eraseToAnyPublisher() }
            .sink(receiveCompletion: { [weak self] in
                if case .failure = $0 { self?.tell(student, "status") }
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
        let name = "result/7/\(student)"
        let sender = env.keptForPerson[name] as? GradeSender ?? GradeSender(
            place: .init(env: env, name: name),
            save: { [env] in
                GradeSubmission(courseID: "1", assignmentID: "7", userID: student, excused: $0.excused, grade: $0.grade)
                    .fetchWithFuture(environment: env)
                    .mapToVoid()
                    .eraseToAnyPublisher()
            },
            sayOnOtherPage: { [weak self] _ in self?.tell(student, "result") },
            scheduler: .immediate
        )
        let interactor = RubricGradingInteractorLive.sender(assignment: assignment, submission: submission, env: env)
        interactor.line = sender
        interactor.showOnOtherPage = { [weak self] _ in self?.tell(student, "matrix") }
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
                tell(student, "matrix")
                // A page beside the one on the screen asks nothing.
                if shown == student { page.isQuestionOpen = true } else { page.interactor.takeBackUnsaved() }
            }
            .store(in: &page.subscriptions)
        return page
    }

    private func tell(_ student: String, _ what: String) {
        log.append("  \(student) is told: \(what) not saved")
        told.insert(student)
    }

    /// Those of the second student are over 1000, so that they are known on the server.
    private func number(for student: String) -> Double {
        Double(Int.random(in: 1...9, using: &dice)) + (student == students[0] ? 0 : 1000)
    }

    // MARK: - Server

    private func submissionID(_ student: String) -> String { "s\(student)" }

    private func addDoors(for student: String) {
        let grade = PutSubmissionGradeRequest(courseID: "1", assignmentID: "7", userID: student)
        let read = GetSubmission(context: .course("1"), assignmentID: "7", userID: student).request
        let late = UpdateSubmissionGradeStatusRequest(submissionId: submissionID(student), latePolicyStatus: "late")
        let excused = UpdateSubmissionGradeStatusRequest(submissionId: submissionID(student), latePolicyStatus: "excused")
        let new: [(Door, APIMock)] = [
            (.grade, env.api.mock(withData: grade) { _ in (nil, nil, nil) }),
            (.read, env.api.mock(withData: read) { _ in (nil, nil, nil) }),
            (.lateStatus, env.api.mock(withData: late) { _ in (nil, nil, nil) }),
            (.excusedStatus, env.api.mock(withData: excused) { _ in (nil, nil, nil) })
        ]
        for (door, mock) in new {
            mock.suspend()
            doors.append((student, door, mock))
        }
    }

    private var waiting: [(student: String, door: Door, mock: APIMock, task: MockAPITask)] {
        doors.flatMap { door in door.mock.queue.map { (door.student, door.door, door.mock, $0) } }
    }

    private func moveOneRequest(_ end: End? = nil) {
        guard let next = waiting.randomElement(using: &dice) else { return }
        guard answers[ObjectIdentifier(next.task)] == nil else { return deliver(next.task, of: next.student, next.door, next.mock) }
        // The server takes the questions at one door in their order. Else nobody could know which answer is the newer one.
        let task = next.mock.queue.first { answers[ObjectIdentifier($0)] == nil } ?? next.task
        let hasTrouble = Double.random(in: 0..<1, using: &dice) < trouble
        let isLost = Bool.random(using: &dice)
        serve(task, of: next.student, next.door, end ?? (hasTrouble ? isLost ? .lost : .refused : .saved))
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
        // Without a result in the answer it can be right by chance, and the message still counts.
        if answer.error == nil, answer.data != nil, isRight(student) { told.remove(student) }
    }

    private func save(_ body: PutSubmissionGradeRequest.Body?, of student: String) {
        if let matrix = body?.rubric_assessment {
            // Each matrix sets the result, also one that has only a new note.
            let points = matrix.values.compactMap(\.points)
            work[student] = Work(matrix: matrix, score: points.isEmpty ? nil : points.reduce(0, +))
        } else {
            work[student]?.isExcused = body?.submission?.excuse == true
            work[student]?.score = Double(body?.submission?.posted_grade ?? "")
        }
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
            assignment_id: "7",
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
