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

    private struct Job {
        /// Nil for a change of the status. It waits here too, because it can take away the result.
        let grade: Grade?
        let setsResult: Bool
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
        state.send(.saving)
        add(Job(grade: grade, setsResult: true, askers: shownPages(), work: { [save] in save(grade) }, done: { _ in }))
    }

    func sendAgain() {
        guard state.value == .failure, let unsavedGrade else { return }
        send(unsavedGrade)
    }

    /// For the menu of the status.
    /// - parameter setsResult: True if the teacher must hear of an error also when the page is closed.
    func run(setsResult: Bool, _ work: @escaping () -> Answer) -> Answer {
        Future<Void, Error> { [self] done in
            add(Job(grade: nil, setsResult: setsResult, askers: shownPages(), work: work) {
                switch $0 {
                case .finished: done(.success(()))
                case .failure(let error): done(.failure(error))
                }
            })
        }
        .eraseToAnyPublisher()
    }

    /// The teacher has made a newer choice that sets the result in another way.
    func forgetGrade() {
        waiting.removeAll { $0.grade != nil }
        unsavedGrade = nil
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
        } else if let status = lost.last(where: \.setsResult) {
            sayStatusError(error, of: status)
        }
    }

    /// The page that asked shows it itself. Another page of the same student knows nothing of it.
    private func sayStatusError(_ error: Error, of job: Job) {
        guard job.grade == nil, job.setsResult, !job.askers.allObjects.contains(where: { pages.contains($0) }) else { return }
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
