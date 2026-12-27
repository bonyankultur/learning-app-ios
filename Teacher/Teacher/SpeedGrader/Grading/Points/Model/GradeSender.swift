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
import CombineSchedulers
import Core
import Foundation

/// Sends the results of one student in one task, one after the other. Two at the same time could arrive in the wrong order.
///
/// The environment keeps it by name while something is on its way. So a page of the same student that opens again gets the same sender and
/// knows what is on its way. It holds no page and no object of the store.
final class GradeSender {

    struct Grade: Equatable {
        let excused: Bool?
        let grade: String?
    }

    /// A step of the matrix, a result or "Excused": a higher number is newer. So the answers can come in any order, and it is still known which
    /// choice counts. It is one row of numbers for all students, because a page that opens again can have a new sender.
    typealias ChoiceNumber = Int
    private static var lastNumber: ChoiceNumber = 0

    typealias Answer = AnyPublisher<Void, Error>

    struct Place {
        let env: AppEnvironment
        let name: String
    }

    /// A place in the line that is taken before it is known what goes out. The matrix must sometimes read the server first, and a number that the
    /// teacher types meanwhile is newer.
    final class Turn {
        private var work: (() -> Answer)?
        private var onLost: (() -> Void)?
        private var isReached = false
        private var isGivenUp = false
        private var isLost = false
        private let answer = PassthroughSubject<Void, Error>()
        private var subscription: AnyCancellable?

        /// - parameter onLost: Another person has logged in, and it will never go out.
        func use(_ work: @escaping () -> Answer, onLost: @escaping () -> Void) {
            if isLost { return onLost() }
            guard isReached else {
                self.work = work
                self.onLost = onLost
                return
            }
            subscription = work().subscribe(answer)
        }

        /// The line goes on without it. Nothing happens if it is in use.
        func giveUp() {
            guard work == nil, subscription == nil else { return }
            isGivenUp = true
            if isReached { answer.send(completion: .finished) }
        }

        fileprivate func reach() -> Answer {
            isReached = true
            onLost = nil
            if isGivenUp { return Just(()).setFailureType(to: Error.self).eraseToAnyPublisher() }
            guard let work else { return answer.eraseToAnyPublisher() }
            self.work = nil
            return work()
        }

        fileprivate func lose() {
            isLost = true
            work = nil
            let tell = onLost
            onLost = nil
            tell?()
        }
    }

    private struct Job {
        /// Nil for a change of the status or of the matrix. They wait here too, because they can change the result.
        let grade: Grade?
        /// Nil if it does not set the result: another status, the days of a late work, and the matrix, which has a number for each step.
        var number: ChoiceNumber?
        /// Only for "Excused".
        let saysError: Bool
        var isMatrix = false
        /// Those that were on the screen then. Weak, because a page can close before the answer.
        let askers: NSHashTable<AnyObject>
        let work: () -> Answer
        let done: (Subscribers.Completion<Error>) -> Void
    }

    // MARK: - Outputs

    /// Of the result, not of the status.
    let state = CurrentValueSubject<GradeSavingState, Never>(.idle)
    /// The newest result that the server does not have. Nil also while a newer choice has its place.
    var unsavedGrade: Grade? { replacedBy == nil ? kept?.grade : nil }

    /// A result, or a matrix that sets it, that would take "Excused" away when it arrives.
    var hasResultAfterExcused: Bool {
        if unsavedGrade != nil { return true }
        return ([running].compactMap { $0 } + waiting).reversed().prefix { !$0.saysError }.contains(where: \.isMatrix)
    }

    // MARK: - Private

    private let place: Place?
    /// The choices of one teacher must not go out with the login of the next one.
    private let personID: String?
    private let save: (Grade) -> Answer
    /// For an error that no page can show.
    private let sayOnOtherPage: (Error) -> Void
    private let scheduler: AnySchedulerOf<DispatchQueue>
    private let pages = NSHashTable<AnyObject>.weakObjects()
    private var waiting: [Job] = []
    private var running: Job?
    private var lastError: Error?
    /// The newest result that the server does not have. It goes when it arrives, or when a newer choice arrives.
    private var kept: (grade: Grade, number: ChoiceNumber)?
    /// The step or "Excused" that has taken the place of `kept`. If the server refuses it, nobody has the result, and it is offered again.
    private var replacedBy: ChoiceNumber?
    /// Of a result or of "Excused".
    private var lastArrived: ChoiceNumber = 0

    private var isSamePerson: Bool { place.map { $0.env.currentSession?.uniqueID == personID } ?? true }
    /// False when the person has changed since the work began, also if the same one is back: the environment then forgets all that it kept.
    private var isKept: Bool { place.map { $0.env.root.keptForPerson[$0.name] as? GradeSender === self } ?? true }

    // MARK: - Init

    static func sender(
        courseID: String,
        assignmentID: String,
        userID: String,
        env: AppEnvironment,
        sayOnOtherPage: @escaping (Error) -> Void
    ) -> GradeSender {
        let place = Place(env: env, name: "result/\(assignmentID)/\(userID)")
        return env.root.keptForPerson[place.name] as? GradeSender ?? GradeSender(
            place: place,
            save: {
                GradeSubmission(courseID: courseID, assignmentID: assignmentID, userID: userID, excused: $0.excused, grade: $0.grade)
                    .fetchWithFuture(environment: env)
                    .mapToVoid()
                    .eraseToAnyPublisher()
            },
            sayOnOtherPage: sayOnOtherPage
        )
    }

    /// - parameter place: Nil if nothing has to stay after the page.
    init(
        place: Place? = nil,
        save: @escaping (Grade) -> Answer,
        sayOnOtherPage: @escaping (Error) -> Void,
        scheduler: AnySchedulerOf<DispatchQueue> = .main
    ) {
        self.place = place
        self.personID = place?.env.currentSession?.uniqueID
        self.save = save
        self.sayOnOtherPage = sayOnOtherPage
        self.scheduler = scheduler
    }

    // MARK: - Pages

    func didShow(_ page: AnyObject) {
        pages.add(page)
    }

    /// The mark for a failed save goes with the last page that shows it.
    func didLeave(_ page: AnyObject) {
        guard pages.contains(page) else { return }
        pages.remove(page)
        if state.value == .failure, let lastError { sayIfNoPageIsShown(lastError) }
    }

    // MARK: - Send

    /// Only the newest result waits.
    func send(_ grade: Grade) {
        waiting.removeAll { $0.grade != nil }
        let number = Self.nextNumber()
        kept = (grade, number)
        replacedBy = nil
        state.send(.saving)
        add(Job(grade: grade, number: number, saysError: false, askers: shownPages(), work: { [save] in save(grade) }, done: { _ in }))
    }

    func sendAgain() {
        guard state.value == .failure, let unsavedGrade else { return }
        send(unsavedGrade)
    }

    /// The matrix has set the result, and the one from before could not be sent again. The mark offers to send it once more.
    /// - parameter step: The newest one in that matrix. The result is as old, so a newer step takes its place.
    func resultIsLost(_ grade: Grade, step: ChoiceNumber, _ error: Error) {
        // A newer one that waits sets it anyway. And one that the teacher has typed and that was not saved is worth more.
        guard !waiting.contains(where: { $0.grade != nil || $0.saysError }) else { return }
        guard kept == nil else {
            // The mark stands on the page already. But the page can be closed, and the line about it was before this error.
            if state.value == .failure { sayIfNoPageIsShown(error) }
            return
        }
        kept = (grade, step)
        replacedBy = nil
        fail(error)
    }

    // MARK: - Order of the choices

    private static func nextNumber() -> ChoiceNumber {
        lastNumber += 1
        return lastNumber
    }

    /// For a step or "Excused". If a choice has the place of an unsaved result already, this one has it now.
    func takeNumber() -> ChoiceNumber {
        let number = Self.nextNumber()
        if replacedBy != nil { replacedBy = number }
        return number
    }

    /// The server has a result, or "Excused", that the teacher chose after this step.
    func hasResult(after step: ChoiceNumber) -> Bool { lastArrived > step }

    /// The server has set the result by a step, or it has "Excused". An unsaved result that is newer stays.
    func choiceDidArrive(_ number: ChoiceNumber) {
        guard let kept, kept.number < number else { return }
        self.kept = nil
        replacedBy = nil
        lastError = nil
        if state.value == .failure { state.send(.idle) }
    }

    /// - returns: True if the result whose place this choice had is offered again.
    @discardableResult
    func choiceDidFail(_ number: ChoiceNumber, _ error: Error) -> Bool {
        guard let kept, let replacedBy, replacedBy <= number else { return false }
        self.replacedBy = nil
        // The result is still on its way, and it says itself how that ends.
        if running?.number == kept.number {
            state.send(.saving)
            return false
        }
        fail(error)
        return true
    }

    /// For the menu of the status. Only "Excused" takes the place of a result. Another status sets none, so a result that was refused is still
    /// missing after it.
    /// - parameter saysError: True for "Excused". The teacher must hear of its error also when the page is closed.
    func run(saysError: Bool, _ work: @escaping () -> Answer) -> Answer {
        let number = saysError ? takeNumber() : nil
        return Future<Void, Error> { [self] done in
            add(Job(grade: nil, number: number, saysError: saysError, askers: shownPages(), work: work) {
                switch $0 {
                case .finished: done(.success(()))
                case .failure(let error): done(.failure(error))
                }
            })
        }
        .eraseToAnyPublisher()
    }

    /// For the matrix. It says its errors itself. Each turn must be used or given up, or the line stands still.
    func takeTurn() -> Turn {
        let turn = Turn()
        var job = Job(grade: nil, saysError: false, askers: shownPages(), work: turn.reach) {
            if case .failure = $0 { turn.lose() }
        }
        job.isMatrix = true
        add(job)
        return turn
    }

    /// The teacher has made a newer choice that sets the result in another way.
    @discardableResult
    func forgetGrade() -> ChoiceNumber {
        waiting.removeAll { $0.grade != nil }
        let number = Self.nextNumber()
        if kept != nil { replacedBy = number }
        lastError = nil
        // One that is on its way still says that it is saved.
        if state.value == .failure || (state.value == .saving && running?.grade == nil) { state.send(.idle) }
        return number
    }

    // MARK: - Private Methods

    private func add(_ job: Job) {
        waiting.append(job)
        runNext()
    }

    private func runNext() {
        guard running == nil else { return }
        guard isSamePerson else { return end() }
        guard !waiting.isEmpty else {
            if let place, isKept { place.env.root.keptForPerson[place.name] = nil }
            return
        }

        let job = waiting.removeFirst()
        running = job
        if let place { place.env.root.keptForPerson[place.name] = self }
        // Strong: the next ones wait for this answer, and the page can close before it comes.
        var subscription: AnyCancellable?
        subscription = job.work()
            .receive(on: scheduler)
            .sink(
                receiveCompletion: { [self] completion in
                    subscription?.cancel()
                    subscription = nil
                    didFinish(job, completion)
                },
                receiveValue: { _ in }
            )
    }

    private func didFinish(_ job: Job, _ completion: Subscribers.Completion<Error>) {
        running = nil
        let isEnded = !isKept
        let isOfferedAgain = job.saysError ? excusedDidFinish(job, completion) : false
        if job.grade != nil { gradeDidFinish(job, completion) }
        job.done(completion)
        // One line is enough where no page can show what has failed.
        if case .failure(let error) = completion, !isOfferedAgain || !pages.allObjects.isEmpty { sayStatusError(error, of: job) }

        if isEnded { end() } else { runNext() }
    }

    /// - returns: True if the result whose place "Excused" had is offered again.
    private func excusedDidFinish(_ job: Job, _ completion: Subscribers.Completion<Error>) -> Bool {
        guard let number = job.number else { return false }
        if case .failure(let error) = completion { return choiceDidFail(number, error) }
        lastArrived = number
        choiceDidArrive(number)
        return false
    }

    private func gradeDidFinish(_ job: Job, _ completion: Subscribers.Completion<Error>) {
        if case .finished = completion, let number = job.number {
            lastArrived = number
            if let kept, kept.number <= number {
                self.kept = nil
                replacedBy = nil
            }
        }
        // A newer one waits, and it says how it ends.
        guard !waiting.contains(where: { $0.grade != nil }) else { return }

        if case .failure(let error) = completion {
            fail(error)
        } else {
            // An older one can arrive after a newer one has come to nothing. The newer one is still missing then.
            state.send(unsavedGrade == nil ? .saved : .failure)
        }
    }

    private func fail(_ error: Error) {
        // The teacher has made a newer choice elsewhere meanwhile.
        guard unsavedGrade != nil else { return state.send(.idle) }
        lastError = error
        state.send(.failure)
        sayIfNoPageIsShown(error)
    }

    /// The person has changed. What waits never goes out, or it could cross with the choices of a new page if the same person is back.
    private func end() {
        let lost = waiting
        waiting = []
        guard !lost.isEmpty else { return }
        let error = NSError.internalError()
        lost.forEach { $0.done(.failure(error)) }
        if lost.contains(where: { $0.grade != nil }) {
            fail(error)
        } else if let status = lost.last(where: \.saysError) {
            sayStatusError(error, of: status)
        }
    }

    /// The page that asked shows it itself. Another page of the same student knows nothing of it.
    private func sayStatusError(_ error: Error, of job: Job) {
        guard job.grade == nil, job.saysError, !job.askers.allObjects.contains(where: { pages.contains($0) }) else { return }
        sayOnOtherPage(error)
    }

    private func shownPages() -> NSHashTable<AnyObject> {
        let shown = NSHashTable<AnyObject>.weakObjects()
        for page in pages.allObjects { shown.add(page) }
        return shown
    }

    private func sayIfNoPageIsShown(_ error: Error) {
        if pages.allObjects.isEmpty { sayOnOtherPage(error) }
    }
}

extension GradeSender: HoldsUnsentWork {
    /// What waits does not go out after a change of person.
    var hasUnsentWork: Bool { running != nil || !waiting.isEmpty }
}
