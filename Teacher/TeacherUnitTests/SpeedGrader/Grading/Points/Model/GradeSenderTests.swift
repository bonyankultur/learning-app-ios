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

final class GradeSenderTests: TeacherTestCase {

    private static let testData = (
        five: GradeSender.Grade(excused: nil, grade: "5"),
        six: GradeSender.Grade(excused: nil, grade: "6"),
        seven: GradeSender.Grade(excused: nil, grade: "7")
    )
    private lazy var testData = Self.testData

    private var testee: GradeSender!
    private var page: NSObject!
    /// In the order in which they go out.
    private var sent: [String]!
    private var answers: [PassthroughSubject<Void, Error>]!
    private var errorCount: Int!

    override func setUp() {
        super.setUp()
        sent = []
        answers = []
        errorCount = 0
        page = NSObject()
        testee = makeSender()
        testee.didShow(page)
    }

    override func tearDown() {
        testee = nil
        page = nil
        sent = nil
        answers = nil
        errorCount = nil
        super.tearDown()
    }

    // MARK: - Order

    func test_send_whileOneIsOnItsWay_shouldSendOnlyTheNewestAfterIt() {
        testee.send(testData.five)
        testee.send(testData.six)
        testee.send(testData.seven)
        XCTAssertEqual(sent, ["5"])

        answer()
        XCTAssertEqual(sent, ["5", "7"])
        XCTAssertEqual(testee.state.value, .saving)

        answer()
        XCTAssertEqual(testee.state.value, .saved)
        XCTAssertEqual(testee.unsavedGrade, nil)
    }

    func test_run_shouldWaitForTheResultThatIsOnItsWay() {
        var results: [String] = []
        testee.send(testData.five)

        let subscription = testee.run(saysError: true) { [self] in work("excused") }
            .sink(receiveCompletion: { _ in results.append("excused") }, receiveValue: { _ in })
        testee.forgetGrade()
        XCTAssertEqual(sent, ["5"])

        answer(.failure(NSError.internalError()))
        // The older result does not count any more.
        XCTAssertEqual(sent, ["5", "excused"])
        XCTAssertEqual(testee.state.value, .idle)

        answer()
        XCTAssertEqual(results, ["excused"])
        subscription.cancel()
    }

    func test_send_afterAStatusThatWaits_shouldGoOutAfterIt() {
        testee.send(testData.five)

        // WHEN the teacher chooses "Excused" while the save runs, and types a new number right after it
        _ = testee.run(saysError: true) { [self] in work("excused") }
        testee.forgetGrade()
        testee.send(testData.seven)
        XCTAssertEqual(sent, ["5"])
        answer()
        answer()

        // THEN
        XCTAssertEqual(sent, ["5", "excused", "7"])
        XCTAssertEqual(testee.state.value, .saving)
    }

    func test_forgetGrade_whenItWaitsForAStatus_shouldNotStaySaving() {
        _ = testee.run(saysError: false) { [self] in work("late") }
        testee.send(testData.five)
        XCTAssertEqual(testee.state.value, .saving)

        testee.forgetGrade()
        answer()

        XCTAssertEqual(testee.state.value, .idle)
        XCTAssertEqual(sent, ["late"])
    }

    func test_hasResultAfterExcused_shouldLookAtWhatIsNewerThanExcused() {
        XCTAssertEqual(testee.hasResultAfterExcused, false)

        // WHEN a matrix is on its way
        testee.takeTurn().use({ [self] in work("matrix") }, onLost: {})
        // THEN
        XCTAssertEqual(testee.hasResultAfterExcused, true)

        // WHEN
        _ = testee.run(saysError: true) { [self] in work("excused") }
        _ = testee.run(saysError: false) { [self] in work("late") }
        // THEN
        XCTAssertEqual(testee.hasResultAfterExcused, false)

        // WHEN
        testee.send(testData.five)
        // THEN
        XCTAssertEqual(testee.hasResultAfterExcused, true)
    }

    // MARK: - Turn

    func test_turn_shouldKeepItsPlaceUntilItIsUsed() {
        let turn = testee.takeTurn()
        testee.send(testData.seven)
        XCTAssertEqual(sent, [])

        turn.use({ [self] in work("matrix") }, onLost: {})
        XCTAssertEqual(sent, ["matrix"])

        answer()
        XCTAssertEqual(sent, ["matrix", "7"])
    }

    func test_turn_whenItIsGivenUp_shouldLetTheNextOneGo() {
        // WHEN its turn has come
        testee.takeTurn().giveUp()
        testee.send(testData.five)
        // THEN
        XCTAssertEqual(sent, ["5"])

        // WHEN it still waits
        testee.takeTurn().giveUp()
        testee.send(testData.seven)
        answer()
        // THEN
        XCTAssertEqual(sent, ["5", "7"])
    }

    func test_turn_whenThePersonChanges_shouldBeLost() {
        var lostCount = 0
        testee.send(testData.five)
        let used = testee.takeTurn()
        used.use({ [self] in work("matrix") }, onLost: { lostCount += 1 })
        let notUsed = testee.takeTurn()

        environment.currentSession = .make(userID: "some other id")
        answer()
        XCTAssertEqual(lostCount, 1)

        notUsed.use({ [self] in work("matrix") }, onLost: { lostCount += 1 })
        XCTAssertEqual(lostCount, 2)
        XCTAssertEqual(sent, ["5"])
    }

    // MARK: - Kept while something is on its way

    func test_sender_whileSomethingIsOnItsWay_shouldBeTheSameForThisStudentOnly() {
        XCTAssertEqual(environment.keptForPerson.isEmpty, true)

        // WHEN
        testee.send(testData.five)
        // THEN
        XCTAssertEqual(makeKeptSender(userID: "3") === testee, true)
        XCTAssertEqual(makeKeptSender(userID: "4") === testee, false)
        XCTAssertEqual(makeKeptSender(assignmentID: "8", userID: "3") === testee, false)
        XCTAssertEqual(environment.hasUnsentWorkInMemory, true)

        // WHEN
        answer()
        // THEN
        XCTAssertEqual(makeKeptSender(userID: "3") === testee, false)
        XCTAssertEqual(environment.hasUnsentWorkInMemory, false)
    }

    func test_send_whenThePageIsGone_shouldStillSendTheNextOne() {
        testee.send(testData.five)
        testee.send(testData.seven)
        testee.didLeave(page)
        testee = nil

        answer()

        XCTAssertEqual(sent, ["5", "7"])
    }

    // MARK: - Errors

    func test_failure_shouldBeSaidOnceAndOnlyIfNoPageShowsIt() {
        // WHEN
        testee.send(testData.five)
        answer(.failure(NSError.internalError()))
        // THEN
        XCTAssertEqual(testee.state.value, .failure)
        XCTAssertEqual(testee.unsavedGrade, testData.five)
        XCTAssertEqual(errorCount, 0)

        // WHEN
        testee.didLeave(page)
        testee.didLeave(page)
        // THEN
        XCTAssertEqual(errorCount, 1)

        // WHEN another page is there
        testee.sendAgain()
        let next = NSObject()
        testee.didShow(next)
        answer(.failure(NSError.internalError()))
        // THEN
        XCTAssertEqual(errorCount, 1)
        XCTAssertEqual(testee.state.value, .failure)
    }

    func test_run_whenItFailsAndThePageIsGone_shouldBeSaidOnlyIfItSetsTheResult() {
        testee.didLeave(page)

        // WHEN
        _ = testee.run(saysError: false) { [self] in work("late") }
        answer(.failure(NSError.internalError()))
        // THEN
        XCTAssertEqual(errorCount, 0)

        // WHEN
        _ = testee.run(saysError: true) { [self] in work("excused") }
        answer(.failure(NSError.internalError()))
        // THEN
        XCTAssertEqual(errorCount, 1)
    }

    func test_run_whenItFailsAfterThePageHasOpenedAgain_shouldBeSaid() {
        _ = testee.run(saysError: true) { [self] in work("excused") }

        // WHEN the new page did not ask, so it shows nothing
        testee.didLeave(page)
        let next = NSObject()
        testee.didShow(next)
        answer(.failure(NSError.internalError()))

        // THEN
        XCTAssertEqual(errorCount, 1)
        withExtendedLifetime(next) {}
    }

    func test_run_whenItFailsOnThePageThatAsked_shouldNotBeSaidTwice() {
        _ = testee.run(saysError: true) { [self] in work("excused") }

        answer(.failure(NSError.internalError()))

        XCTAssertEqual(errorCount, 0)
    }

    // MARK: - The result from before a note

    func test_resultIsLost_shouldOfferItUntilAStepArrives() {
        let step = testee.takeNumber()

        // WHEN
        testee.resultIsLost(testData.seven, step: step, NSError.internalError())
        // THEN
        XCTAssertEqual(testee.state.value, .failure)
        XCTAssertEqual(testee.unsavedGrade, testData.seven)

        // WHEN
        testee.choiceDidArrive(testee.takeNumber())
        // THEN
        XCTAssertEqual(testee.state.value, .idle)
        XCTAssertEqual(testee.unsavedGrade, nil)
    }

    func test_resultIsLost_whenATypedOneWasNotSaved_shouldKeepTheTypedOne() {
        let step = testee.takeNumber()
        refuse(testData.seven)

        testee.resultIsLost(testData.five, step: step, NSError.internalError())

        XCTAssertEqual(testee.unsavedGrade, testData.seven)
    }

    func test_resultIsLost_whenATypedOneWasNotSavedAndThePageIsGone_shouldBeSaid() {
        refuse(testData.seven)
        testee.didLeave(page)
        XCTAssertEqual(errorCount, 1)

        testee.resultIsLost(testData.five, step: testee.takeNumber(), NSError.internalError())

        XCTAssertEqual(errorCount, 2)
        XCTAssertEqual(testee.unsavedGrade, testData.seven)
    }

    // MARK: - Order of the choices

    func test_choiceDidArrive_shouldForgetOnlyAnOlderResult() {
        let stepBefore = testee.takeNumber()
        refuse(testData.seven)

        // WHEN
        testee.choiceDidArrive(stepBefore)
        // THEN
        XCTAssertEqual(testee.unsavedGrade, testData.seven)
        XCTAssertEqual(testee.state.value, .failure)

        // WHEN
        testee.choiceDidArrive(testee.takeNumber())
        // THEN
        XCTAssertEqual(testee.unsavedGrade, nil)
        XCTAssertEqual(testee.state.value, .idle)
    }

    /// Step A, then 7, then step B. A is saved, and B is refused.
    func test_choiceDidFail_whenAnOlderStepHasArrived_shouldOfferTheResultBetweenThem() {
        testee.takeTurn().use({ [self] in work("A") }, onLost: {})
        let stepA = testee.forgetGrade()
        testee.send(testData.seven)
        let stepB = testee.forgetGrade()

        // WHEN
        testee.choiceDidArrive(stepA)
        answer()
        // THEN
        XCTAssertEqual(testee.state.value, .idle)

        // WHEN
        testee.choiceDidFail(stepB, NSError.internalError())
        // THEN
        XCTAssertEqual(testee.state.value, .failure)
        XCTAssertEqual(testee.unsavedGrade, testData.seven)
        XCTAssertEqual(sent, ["A"])
    }

    func test_choiceDidFail_whenANewerChoiceHasThePlace_shouldWaitForThatOne() {
        refuse(testData.seven)
        let step = testee.forgetGrade()
        let newerStep = testee.forgetGrade()

        // WHEN
        testee.choiceDidFail(step, NSError.internalError())
        // THEN
        XCTAssertEqual(testee.state.value, .idle)

        // WHEN
        testee.choiceDidFail(newerStep, NSError.internalError())
        // THEN
        XCTAssertEqual(testee.state.value, .failure)
        XCTAssertEqual(testee.unsavedGrade, testData.seven)
    }

    func test_choiceDidFail_whenTheResultHasArrivedAllTheSame_shouldOfferNothing() {
        testee.send(testData.seven)
        let step = testee.forgetGrade()

        answer()
        testee.choiceDidFail(step, NSError.internalError())

        XCTAssertEqual(testee.unsavedGrade, nil)
        XCTAssertEqual(testee.state.value, .saved)
    }

    func test_choiceDidFail_whileTheResultIsStillOnItsWay_shouldWaitForItsAnswer() {
        testee.send(testData.seven)
        let step = testee.forgetGrade()

        // WHEN
        testee.choiceDidFail(step, NSError.internalError())
        // THEN
        XCTAssertEqual(testee.state.value, .saving)

        // WHEN
        answer(.failure(NSError.internalError()))
        // THEN
        XCTAssertEqual(testee.state.value, .failure)
        XCTAssertEqual(testee.unsavedGrade, testData.seven)
    }

    func test_send_whenAnOlderResultArrivesAfterANewerOneHasComeToNothing_shouldKeepTheOffer() {
        testee.send(testData.five)
        testee.send(testData.seven)
        // The step takes the place of 7, which has not gone out, and comes to nothing.
        testee.choiceDidFail(testee.forgetGrade(), NSError.internalError())
        XCTAssertEqual(testee.state.value, .failure)

        answer()

        XCTAssertEqual(sent, ["5"])
        XCTAssertEqual(testee.state.value, .failure)
        XCTAssertEqual(testee.unsavedGrade, testData.seven)
    }

    func test_run_excusedAfterARefusedResult_shouldGiveItBackOnlyIfItIsRefusedToo() {
        refuse(testData.seven)

        // WHEN
        testee.forgetGrade()
        _ = testee.run(saysError: true) { [self] in work("excused") }
        XCTAssertEqual(testee.state.value, .idle)
        answer(.failure(NSError.internalError()))
        // THEN
        XCTAssertEqual(testee.state.value, .failure)
        XCTAssertEqual(testee.unsavedGrade, testData.seven)

        // WHEN
        testee.forgetGrade()
        _ = testee.run(saysError: true) { [self] in work("excused") }
        answer()
        testee.choiceDidFail(testee.takeNumber(), NSError.internalError())
        // THEN
        XCTAssertEqual(testee.state.value, .idle)
        XCTAssertEqual(testee.unsavedGrade, nil)
    }

    func test_run_anotherStatusAfterARefusedResult_shouldLeaveTheOffer() {
        refuse(testData.seven)

        for completion in [Subscribers.Completion<Error>.finished, .failure(NSError.internalError())] {
            _ = testee.run(saysError: false) { [self] in work("late") }
            answer(completion)

            XCTAssertEqual(testee.state.value, .failure)
            XCTAssertEqual(testee.unsavedGrade, testData.seven)
        }
    }

    func test_run_whenItFailsWithoutAPageAfterARefusedResult_shouldSayOneLine() {
        refuse(testData.seven)
        testee.forgetGrade()
        _ = testee.run(saysError: true) { [self] in work("excused") }
        testee.didLeave(page)
        XCTAssertEqual(errorCount, 0)

        answer(.failure(NSError.internalError()))

        XCTAssertEqual(errorCount, 1)
    }

    func test_hasResultAfter_shouldBeTrueOnlyWhenItHasArrived() {
        let step = testee.takeNumber()
        testee.send(testData.seven)
        XCTAssertEqual(testee.hasResult(after: step), false)

        answer()
        XCTAssertEqual(testee.hasResult(after: step), true)
        XCTAssertEqual(testee.hasResult(after: testee.takeNumber()), false)

        // WHEN
        let nextStep = testee.takeNumber()
        _ = testee.run(saysError: true) { [self] in work("excused") }
        answer()
        // THEN
        XCTAssertEqual(testee.hasResult(after: nextStep), true)
    }

    // MARK: - Another person

    func test_waiting_whenThePersonChangesAndComesBack_shouldNeverGoOut() {
        let session = environment.currentSession
        testee.send(testData.five)
        testee.send(testData.seven)

        environment.currentSession = .make(userID: "some other id")
        environment.currentSession = session
        answer()

        XCTAssertEqual(sent, ["5"])
        XCTAssertEqual(testee.state.value, .failure)
        XCTAssertEqual(testee.hasUnsentWork, false)
        XCTAssertEqual(makeKeptSender(userID: "3") === testee, false)
    }

    func test_send_whenAnotherPersonHasLoggedIn_shouldFailAndSendNothing() {
        environment.currentSession = .make(userID: "some other id")

        testee.send(testData.five)

        XCTAssertEqual(sent, [])
        XCTAssertEqual(testee.state.value, .failure)
    }

    // MARK: - Private helpers

    private func makeSender() -> GradeSender {
        GradeSender(
            place: .init(env: environment, name: "result/7/3"),
            save: { [unowned self] in work($0.grade ?? "") },
            sayOnOtherPage: { [unowned self] _ in errorCount += 1 },
            scheduler: .immediate
        )
    }

    private func makeKeptSender(assignmentID: String = "7", userID: String) -> GradeSender {
        .sender(courseID: "1", assignmentID: assignmentID, userID: userID, env: environment, sayOnOtherPage: { _ in })
    }

    private func work(_ name: String) -> AnyPublisher<Void, Error> {
        sent.append(name)
        answers.append(.init())
        return answers[answers.count - 1].eraseToAnyPublisher()
    }

    private func refuse(_ grade: GradeSender.Grade) {
        testee.send(grade)
        answer(.failure(NSError.internalError()))
    }

    /// To the one that is on its way.
    private func answer(_ completion: Subscribers.Completion<Error> = .finished) {
        answers.last?.send(completion: completion)
    }
}
