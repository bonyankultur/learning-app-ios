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
    /// The newest result that the server does not have. Nil also if the teacher has made a newer choice elsewhere.
    private(set) var unsavedGrade: Grade?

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
    /// True if the unsaved result is the one from before a note. A step that arrives later takes its place.
    private var isUnsavedFromBeforeNote = false
    /// The one whose place a step of the matrix has taken, until the step has arrived. If the server refuses the step, nobody has this one.
    private var gradeBeforeStep: Grade?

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
        unsavedGrade = grade
        gradeBeforeStep = nil
        isUnsavedFromBeforeNote = false
        state.send(.saving)
        add(Job(grade: grade, saysError: false, askers: shownPages(), work: { [save] in save(grade) }, done: { _ in }))
    }

    func sendAgain() {
        guard state.value == .failure, let unsavedGrade else { return }
        send(unsavedGrade)
    }

    /// The matrix has set the result, and the one from before could not be sent again. The mark offers to send it once more.
    func resultIsLost(_ grade: Grade, _ error: Error) {
        // A newer one that waits sets it anyway. And one that the teacher has typed and that was not saved is worth more.
        guard unsavedGrade == nil, !waiting.contains(where: { $0.grade != nil || $0.saysError }) else { return }
        unsavedGrade = grade
        isUnsavedFromBeforeNote = true
        fail(error)
    }

    /// A step or points of the matrix have arrived, and the server has set the result by them.
    func choiceDidArrive() {
        gradeBeforeStep = nil
        guard isUnsavedFromBeforeNote, state.value == .failure else { return }
        isUnsavedFromBeforeNote = false
        unsavedGrade = nil
        lastError = nil
        state.send(.idle)
    }

    /// The server has refused a step or points of the matrix.
    func choiceDidFail(_ error: Error) {
        guard let grade = gradeBeforeStep else { return }
        gradeBeforeStep = nil
        guard unsavedGrade == nil, !waiting.contains(where: \.saysError) else { return }
        unsavedGrade = grade
        fail(error)
    }

    /// For the menu of the status.
    /// - parameter saysError: True if the teacher must hear of an error also when the page is closed.
    func run(saysError: Bool, _ work: @escaping () -> Answer) -> Answer {
        // The status is newer.
        gradeBeforeStep = nil
        return Future<Void, Error> { [self] done in
            add(Job(grade: nil, saysError: saysError, askers: shownPages(), work: work) {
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
    /// - parameter isStep: It is a step or points of the matrix.
    func forgetGrade(isStep: Bool = false) {
        gradeBeforeStep = isStep ? unsavedGrade ?? gradeBeforeStep : nil
        waiting.removeAll { $0.grade != nil }
        unsavedGrade = nil
        isUnsavedFromBeforeNote = false
        lastError = nil
        // One that is on its way still says that it is saved.
        if state.value == .failure || (state.value == .saving && running?.grade == nil) { state.send(.idle) }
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
        if job.grade != nil { gradeDidFinish(job, completion) }
        job.done(completion)
        if case .failure(let error) = completion { sayStatusError(error, of: job) }

        if isEnded { end() } else { runNext() }
    }

    private func gradeDidFinish(_ job: Job, _ completion: Subscribers.Completion<Error>) {
        // A newer one waits, and it says how it ends.
        guard !waiting.contains(where: { $0.grade != nil }) else { return }
        if case .finished = completion, job.grade == gradeBeforeStep { gradeBeforeStep = nil }

        if case .failure(let error) = completion {
            fail(error)
        } else {
            unsavedGrade = nil
            state.send(.saved)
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
