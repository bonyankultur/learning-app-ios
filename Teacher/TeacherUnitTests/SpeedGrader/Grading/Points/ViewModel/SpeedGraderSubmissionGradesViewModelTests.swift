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

import XCTest
import Combine
import CombineSchedulers
@testable import Core
import TestsFoundation
@testable import Teacher

class SpeedGraderSubmissionGradesViewModelTests: TeacherTestCase {
    private enum TestData {
        static let sampleGradeState = GradeState(
            gradingType: .points,
            pointsPossibleText: "100 pts",
            pointsPossibleAccessibilityText: "100 points",
            gradeOptions: [],
            isGraded: true,
            isExcused: false,
            isGradedButNotPosted: false,
            hasLateDeduction: false,
            score: 85,
            originalGrade: nil,
            originalScoreWithoutMetric: "85",
            originalGradeWithoutMetric: nil,
            finalGradeWithoutMetric: "85",
            pointsDeductedText: "0 pts",
            pointsDeductedAccessibilityText: "0 points"
        )
    }
    private var gradeInteractorMock: GradeInteractorMock!
    private var viewModel: SpeedGraderSubmissionGradesViewModel!
    private var cancellables: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        gradeInteractorMock = GradeInteractorMock()
        cancellables = Set<AnyCancellable>()

        let assignment = Assignment.make(from: .make(), in: databaseClient)
        let submission = Submission.make(from: .make(), in: databaseClient)

        viewModel = SpeedGraderSubmissionGradesViewModel(
            assignment: assignment,
            submission: submission,
            gradeInteractor: gradeInteractorMock,
            mainScheduler: .immediate
        )
    }

    override func tearDown() {
        cancellables = nil
        viewModel = nil
        gradeInteractorMock = nil
        super.tearDown()
    }

    func test_shouldShowComments_shouldBeTrueOnlyIfPupilsHaveALogin() {
        XCTAssertEqual(viewModel.shouldShowComments, true)

        useSchool(["pupils": false])

        XCTAssertEqual(viewModel.shouldShowComments, false)
    }

    // MARK: - Grade State Updates

    func test_gradeStateChanges_updateStateAndSliderValue() {
        gradeInteractorMock.gradeStateSubject.send(TestData.sampleGradeState)

        XCTAssertEqual(viewModel.gradeState, TestData.sampleGradeState)
        XCTAssertEqual(viewModel.sliderValue, 85)
    }

    // MARK: - User Action Tests

    func test_removeGrade_callsSaveGradeWithEmptyString() {
        viewModel.removeGrade()

        XCTAssertTrue(gradeInteractorMock.saveGradeCalled)
        XCTAssertNil(gradeInteractorMock.lastExcused)
        XCTAssertEqual(gradeInteractorMock.lastGrade, "")
    }

    func test_excuseStudent_callsSaveGradeWithExcusedTrue() {
        viewModel.excuseStudent()

        XCTAssertTrue(gradeInteractorMock.saveGradeCalled)
        XCTAssertEqual(gradeInteractorMock.lastExcused, true)
        XCTAssertNil(gradeInteractorMock.lastGrade)
    }

    func test_setGrade_callsSaveGradeWithProvidedGrade() {
        viewModel.setGradeFromTextField("42", inputType: .points)

        XCTAssertTrue(gradeInteractorMock.saveGradeCalled)
        XCTAssertNil(gradeInteractorMock.lastExcused)
        XCTAssertEqual(gradeInteractorMock.lastGrade, "42.0")
    }

    func test_setGradeFromTextField_whenWrittenInSwedish_shouldSendTheDot() {
        let swedish = Locale(identifier: "sv_SE")

        // WHEN
        viewModel.setGradeFromTextField("2,5", inputType: .points, locale: swedish)
        // THEN
        XCTAssertEqual(gradeInteractorMock.lastGrade, "2.5")

        // WHEN
        gradeInteractorMock.answer()
        viewModel.setGradeFromTextField("0,5", inputType: .points, locale: swedish)
        // THEN
        XCTAssertEqual(gradeInteractorMock.lastGrade, "0.5")

        // WHEN
        gradeInteractorMock.answer()
        viewModel.setGradeFromTextField("83,33", inputType: .percentage, locale: swedish)
        // THEN
        XCTAssertEqual(gradeInteractorMock.lastGrade, "83.33%")
    }

    func test_setGradeFromTextField_whenEmpty_shouldRemoveTheResult() {
        viewModel.setGradeFromTextField("", inputType: .points)

        XCTAssertEqual(gradeInteractorMock.saveGradeCalled, true)
        XCTAssertEqual(gradeInteractorMock.lastGrade, "")
        XCTAssertEqual(gradeInteractorMock.lastExcused, nil)
    }

    func test_sendTextAgainIfNotSaved_shouldSendOnlyTheTextThatFailed() {
        // WHEN nothing has failed
        viewModel.sendTextAgainIfNotSaved("5", inputType: .points)
        // THEN
        XCTAssertEqual(gradeInteractorMock.saveGradeCalled, false)

        // WHEN
        viewModel.setGradeFromTextField("5", inputType: .points)
        gradeInteractorMock.saveGradeSubject.send(completion: .failure(NSError.internalError()))
        gradeInteractorMock.reset()
        viewModel.sendTextAgainIfNotSaved("7", inputType: .points)
        // THEN
        XCTAssertEqual(gradeInteractorMock.saveGradeCalled, false)

        // WHEN
        viewModel.sendTextAgainIfNotSaved("5", inputType: .points)
        // THEN
        XCTAssertEqual(gradeInteractorMock.lastGrade, "5.0")
        XCTAssertEqual(viewModel.gradeSavingState.value, .saving)
    }

    func test_otherChoiceCount_shouldNotCountTheFieldItself() {
        // WHEN
        viewModel.setGradeFromTextField("5", inputType: .points)
        viewModel.setGradeFromTextField("", inputType: .points)
        // THEN
        XCTAssertEqual(viewModel.otherChoiceCount, 0)

        // WHEN
        viewModel.removeGrade()
        viewModel.excuseStudent()
        viewModel.setPointsGrade(7)
        // THEN
        XCTAssertEqual(viewModel.otherChoiceCount, 3)
    }

    func test_setPointsGrade_callsSaveGradeWithPointsAsString() {
        viewModel.setPointsGrade(87.5)

        XCTAssertTrue(gradeInteractorMock.saveGradeCalled)
        XCTAssertNil(gradeInteractorMock.lastExcused)
        XCTAssertEqual(gradeInteractorMock.lastGrade, "87.5")
    }

    func test_setPercentGrade_callsSaveGradeWithPercentageSign() {
        viewModel.setPercentGrade(87.0)

        XCTAssertTrue(gradeInteractorMock.saveGradeCalled)
        XCTAssertNil(gradeInteractorMock.lastExcused)
        XCTAssertEqual(gradeInteractorMock.lastGrade, "87.0%")
    }

    func test_setPercentGrade_callsSaveGradeWithoutRounding() {
        viewModel.setPercentGrade(87.345678)

        XCTAssertTrue(gradeInteractorMock.saveGradeCalled)
        XCTAssertNil(gradeInteractorMock.lastExcused)
        XCTAssertEqual(gradeInteractorMock.lastGrade, "87.345678%")
    }

    // MARK: - Saving State Tests

    func test_gradeSavingState_shouldReflectSaveProgress() {
        XCTAssertEqual(viewModel.gradeSavingState.value, .idle)

        viewModel.setPointsGrade(42)
        XCTAssertEqual(viewModel.gradeSavingState.value, .saving)
    }

    func test_gradeSavingState_whenSaveSucceeds_shouldTransitionToSavedThenAutoHide() {
        let scheduler = DispatchQueue.test
        let testee = makeViewModel(mainScheduler: scheduler.eraseToAnyScheduler())

        testee.setPointsGrade(42)
        gradeInteractorMock.saveGradeSubject.send(())
        gradeInteractorMock.saveGradeSubject.send(completion: .finished)

        scheduler.advance()
        XCTAssertEqual(testee.gradeSavingState.value, .saved)

        scheduler.advance(by: .seconds(3))
        XCTAssertEqual(testee.gradeSavingState.value, .idle)
    }

    func test_gradeSavingState_whenSaveFails_shouldBeFailure() {
        viewModel.setPointsGrade(42)
        gradeInteractorMock.saveGradeSubject.send(completion: .failure(NSError.internalError()))

        XCTAssertEqual(viewModel.gradeSavingState.value, .failure)
    }

    func test_gradeSavingState_whenRetryTapped_shouldRetryWithSameParams() {
        viewModel.excuseStudent()
        gradeInteractorMock.saveGradeSubject.send(completion: .failure(NSError.internalError()))
        XCTAssertEqual(viewModel.gradeSavingState.value, .failure)

        gradeInteractorMock.reset()
        viewModel.gradeSavingRetryTapped()

        XCTAssertEqual(gradeInteractorMock.saveGradeCalled, true)
        XCTAssertEqual(gradeInteractorMock.lastExcused, true)
        XCTAssertEqual(gradeInteractorMock.lastGrade, nil)
        XCTAssertEqual(viewModel.gradeSavingState.value, .saving)
    }

    func test_isShowingGradeSavingErrorAlert_whenGradeSavingFailureTapped_shouldBeTrue() {
        XCTAssertEqual(viewModel.isShowingGradeSavingErrorAlert, false)

        viewModel.gradeSavingFailureTapped()

        XCTAssertEqual(viewModel.isShowingGradeSavingErrorAlert, true)
    }

    // MARK: - One after the other

    func test_save_whileAnotherOneRuns_shouldWaitForItsAnswer() {
        var states: [GradeSavingState] = []
        viewModel.gradeSavingState.sink { states.append($0) }.store(in: &cancellables)
        viewModel.setPointsGrade(5)

        // WHEN
        viewModel.setPointsGrade(6)
        viewModel.setPointsGrade(7)
        // THEN
        XCTAssertEqual(gradeInteractorMock.lastGrade, "5.0")

        // WHEN
        gradeInteractorMock.answer()
        // THEN only the newest one goes out
        XCTAssertEqual(gradeInteractorMock.lastGrade, "7.0")
        XCTAssertEqual(viewModel.gradeSavingState.value, .saving)

        // WHEN
        gradeInteractorMock.answer()
        // THEN the mark goes at once, because no time passes in this test
        XCTAssertEqual(states.suffix(2), [.saved, .idle])
    }

    func test_save_whenThePageHasClosedWhileItWaits_shouldStillGoOut() {
        var testee: SpeedGraderSubmissionGradesViewModel? = makeViewModel()
        testee?.setPointsGrade(5)
        testee?.setPointsGrade(7)
        testee?.didLeave(hasUnreadError: false)
        testee = nil

        gradeInteractorMock.answer(.failure(NSError.internalError()))

        XCTAssertEqual(gradeInteractorMock.lastGrade, "7.0")
    }

    // MARK: - A newer choice in another part of the page

    func test_didChooseElsewhere_shouldDropTheNumberThatWaits() {
        var states: [GradeSavingState] = []
        viewModel.gradeSavingState.sink { states.append($0) }.store(in: &cancellables)
        viewModel.setPointsGrade(5)
        viewModel.setPointsGrade(7)

        viewModel.didChooseElsewhere()
        gradeInteractorMock.answer()

        XCTAssertEqual(gradeInteractorMock.lastGrade, "5.0")
        XCTAssertEqual(states.suffix(2), [.saved, .idle])
    }

    func test_didChooseElsewhere_whenTheOlderNumberFailsAfterIt_shouldNotSetTheMark() {
        var lines: [String] = []
        let testee = makeViewModel { lines.append($0) }
        testee.setPointsGrade(5)

        testee.didChooseElsewhere()
        gradeInteractorMock.answer(.failure(NSError.internalError()))
        testee.didLeave(hasUnreadError: false)

        XCTAssertEqual(testee.gradeSavingState.value, .idle)
        XCTAssertEqual(lines, [])
    }

    func test_unsavedText_whenItIsSaved_shouldStayUntilTheNewValueIsThere() {
        let saver = GradeInteractorMock()
        let sender = GradeSender(
            save: { saver.saveGrade(excused: $0.excused, grade: $0.grade) },
            sayOnOtherPage: { _ in },
            scheduler: .immediate
        )
        sender.send(.init(excused: nil, grade: "7.0"))
        // Time stands still, or the mark for "saved" would go at once.
        let testee = makeViewModel(mainScheduler: DispatchQueue.test.eraseToAnyScheduler(), sender: sender)
        XCTAssertEqual(testee.unsavedText(inputType: .points), "7")

        // WHEN
        saver.answer()
        // THEN
        XCTAssertEqual(testee.gradeSavingState.value, .saved)
        XCTAssertEqual(testee.unsavedText(inputType: .points), "7")

        // WHEN
        gradeInteractorMock.gradeStateSubject.send(.make(score: 7))
        // THEN
        XCTAssertEqual(testee.unsavedText(inputType: .points), nil)
    }

    // MARK: - Message behind the mark

    func test_gradeSavingErrorMessage_shouldNameTheResultThatRetrySends() {
        let fail = { [self] in gradeInteractorMock.answer(.failure(NSError.internalError())) }

        // WHEN
        viewModel.setPointsGrade(7)
        fail()
        // THEN
        XCTAssertEqual(viewModel.gradeSavingErrorMessage, "“\(String.format(pts: 7))” could not be saved. Try again.")

        // WHEN
        viewModel.setPercentGrade(83)
        fail()
        // THEN
        XCTAssertEqual(viewModel.gradeSavingErrorMessage.hasPrefix("“83%”"), true)

        // WHEN
        viewModel.excuseStudent()
        fail()
        // THEN
        XCTAssertEqual(viewModel.gradeSavingErrorMessage.hasPrefix("“Excused”"), true)

        // WHEN
        viewModel.removeGrade()
        fail()
        // THEN
        XCTAssertEqual(viewModel.gradeSavingErrorMessage.hasPrefix("“No Grade”"), true)
    }

    // MARK: - Line in the drawer

    func test_gradeNotSavedMessage_shouldStayUntilTheResultIsSavedOrAnotherOneIsChosen() {
        let fail = { [self] in gradeInteractorMock.answer(.failure(NSError.internalError())) }
        XCTAssertEqual(viewModel.gradeNotSavedMessage, nil)

        // WHEN
        viewModel.setPointsGrade(7)
        // THEN
        XCTAssertEqual(viewModel.gradeNotSavedMessage, nil)

        // WHEN
        fail()
        // THEN
        XCTAssertEqual(viewModel.gradeNotSavedMessage, "“\(String.format(pts: 7))” could not be saved.")

        // WHEN the teacher tries again
        viewModel.gradeSavingRetryTapped()
        XCTAssertEqual(viewModel.gradeNotSavedMessage, nil)
        fail()
        // THEN
        XCTAssertNotNil(viewModel.gradeNotSavedMessage)

        // WHEN
        viewModel.gradeSavingRetryTapped()
        gradeInteractorMock.answer()
        // THEN
        XCTAssertEqual(viewModel.gradeNotSavedMessage, nil)

        // WHEN a step of the matrix sets the result after a failure
        viewModel.setPointsGrade(8)
        fail()
        viewModel.didChooseElsewhere()
        // THEN
        XCTAssertEqual(viewModel.gradeNotSavedMessage, nil)
    }

    func test_gradeNotSavedMessage_shouldNameTheResultThatIsThereNow() {
        gradeInteractorMock.gradeStateSubject.send(.make(gradingType: .points, originalGrade: "7"))
        viewModel.setPointsGrade(7)
        gradeInteractorMock.answer(.failure(NSError.internalError()))
        let line = "“\(String.format(pts: 7))” could not be saved."
        // THEN the phone has not heard of another one yet
        XCTAssertEqual(viewModel.gradeNotSavedMessage, line)

        // WHEN
        gradeInteractorMock.gradeStateSubject.send(.make(gradingType: .points, originalGrade: "9"))
        // THEN
        XCTAssertEqual(viewModel.gradeNotSavedMessage, "\(line) Now: \(String.format(pts: 9)).")

        // WHEN
        gradeInteractorMock.gradeStateSubject.send(.make(gradingType: .points, isExcused: true))
        // THEN
        XCTAssertEqual(viewModel.gradeNotSavedMessage, "\(line) Now: Excused.")

        // WHEN the result is saved
        viewModel.gradeSavingRetryTapped()
        gradeInteractorMock.answer()
        gradeInteractorMock.gradeStateSubject.send(.make(gradingType: .points, originalGrade: "7"))
        // THEN
        XCTAssertEqual(viewModel.gradeNotSavedMessage, nil)
    }

    func test_gradeNotSavedMessage_whenTheStateIsHeard_shouldBeThereAlready() {
        var message: String?
        viewModel.gradeSavingState
            .filter { $0 == .failure }
            .sink { [unowned self] _ in message = viewModel.gradeNotSavedMessage }
            .store(in: &cancellables)

        viewModel.excuseStudent()
        gradeInteractorMock.answer(.failure(NSError.internalError()))

        XCTAssertEqual(message, "“Excused” could not be saved.")
    }

    // MARK: - After the page has closed

    func test_didLeave_whenTheTextWasNoNumber_shouldSayThatItIsNotSaved() {
        var lines: [String] = []
        let testee = makeViewModel { lines.append($0) }

        // WHEN the message comes while the page closes
        testee.setGradeFromTextField("2,,5", inputType: .points)
        testee.didLeave(hasUnreadError: true)
        // THEN
        XCTAssertEqual(lines, ["The grade for a student was not saved."])

        // WHEN the text comes when the page is gone
        testee.setGradeFromTextField("2,,5", inputType: .points)
        // THEN
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(gradeInteractorMock.saveGradeCalled, false)
    }

    func test_save_whenItFailsAfterThePageHasClosed_shouldSayItOnAnotherPage() {
        var lines: [String] = []
        var testee: SpeedGraderSubmissionGradesViewModel? = makeViewModel { lines.append($0) }
        testee?.setPointsGrade(42)
        testee?.didLeave(hasUnreadError: false)
        testee = nil
        XCTAssertEqual(lines, [])

        gradeInteractorMock.saveGradeSubject.send(completion: .failure(NSError.internalError()))

        XCTAssertEqual(lines, ["The grade for a student was not saved."])
    }

    func test_save_whenItFailsOnThePage_shouldSayItWhenTheTeacherLeaves() {
        var lines: [String] = []
        let testee = makeViewModel { lines.append($0) }
        testee.setPointsGrade(42)

        // WHEN
        gradeInteractorMock.saveGradeSubject.send(completion: .failure(NSError.internalError()))
        // THEN the mark on the page says it
        XCTAssertEqual(lines, [])

        // WHEN
        testee.didLeave(hasUnreadError: false)
        testee.didLeave(hasUnreadError: false)
        // THEN
        XCTAssertEqual(lines, ["The grade for a student was not saved."])
    }

    func test_didLeave_whenAllIsSaved_shouldSayNothing() {
        var lines: [String] = []
        let testee = makeViewModel { lines.append($0) }
        testee.setPointsGrade(42)
        gradeInteractorMock.saveGradeSubject.send(completion: .finished)

        testee.didLeave(hasUnreadError: false)

        XCTAssertEqual(lines, [])
    }

    // MARK: - No Grade Button Tests

    func test_isNoGradeButtonDisabled_withoutGradeAndNotExcused_isDisabled() {
        let stateWithoutGrade = GradeState.make(
            isGraded: false,
            isExcused: false
        )

        gradeInteractorMock.gradeStateSubject.send(stateWithoutGrade)

        XCTAssertTrue(viewModel.isNoGradeButtonDisabled)
    }

    func test_isNoGradeButtonDisabled_withGrade_isEnabled() {
        let stateWithGrade = GradeState.make(
            isGraded: true,
            isExcused: false
        )

        gradeInteractorMock.gradeStateSubject.send(stateWithGrade)

        XCTAssertFalse(viewModel.isNoGradeButtonDisabled)
    }

    func test_isNoGradeButtonDisabled_withExcusedGrade_isEnabled() {
        let stateWithExcusedGrade = GradeState.make(
            isGraded: false,
            isExcused: true
        )

        gradeInteractorMock.gradeStateSubject.send(stateWithExcusedGrade)

        XCTAssertFalse(viewModel.isNoGradeButtonDisabled)
    }

    // MARK: - GradeState Extension Tests

    func test_pointsRowModel_returnsNilForPointsGradingWithoutLateDeduction() {
        let state = GradeState.make(
            gradingType: .points,
            pointsPossibleText: "100 pts",
            hasLateDeduction: false,
            score: 85,
            originalScoreWithoutMetric: "85",
            originalGradeWithoutMetric: nil,
            finalGradeWithoutMetric: "85",
            pointsDeductedText: "0 pts"
        )

        XCTAssertNil(state.pointsRowModel)
    }

    func test_pointsRowModel_returnsViewModelForPointsGradingWithLateDeduction() {
        let state = GradeState.make(
            gradingType: .points,
            pointsPossibleText: "100 pts",
            hasLateDeduction: true,
            score: 85,
            originalScoreWithoutMetric: "95",
            originalGradeWithoutMetric: nil,
            finalGradeWithoutMetric: "85",
            pointsDeductedText: "10 pts"
        )

        let result = state.pointsRowModel
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.currentPoints, "95")
        XCTAssertEqual(result?.maxPointsWithUnit, "   / 100 pts")
    }

    func test_pointsRowModel_returnsViewModelForNonPointsGrading() {
        let state = GradeState.make(
            gradingType: .percent,
            pointsPossibleText: "100 pts",
            hasLateDeduction: false,
            score: 85,
            originalScoreWithoutMetric: "85",
            originalGradeWithoutMetric: nil,
            finalGradeWithoutMetric: "85",
            pointsDeductedText: "0 pts"
        )

        let result = state.pointsRowModel
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.currentPoints, "85")
        XCTAssertEqual(result?.maxPointsWithUnit, "   / 100 pts")
    }

    func test_latePenaltyRowModel_returnsNilWhenNoLateDeduction() {
        let state = GradeState.make(
            gradingType: .points,
            pointsPossibleText: "100 pts",
            hasLateDeduction: false,
            score: 85,
            originalScoreWithoutMetric: "85",
            originalGradeWithoutMetric: nil,
            finalGradeWithoutMetric: "85",
            pointsDeductedText: "0 pts"
        )

        XCTAssertNil(state.latePenaltyRowModel)
    }

    func test_latePenaltyRowModel_returnsViewModelWhenHasLateDeduction() {
        let state = GradeState.make(
            gradingType: .points,
            pointsPossibleText: "100 pts",
            hasLateDeduction: true,
            score: 85,
            originalScoreWithoutMetric: "95",
            originalGradeWithoutMetric: nil,
            finalGradeWithoutMetric: "85",
            pointsDeductedText: "-10 pts"
        )

        let result = state.latePenaltyRowModel
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.penaltyText, "-10 pts")
    }

    func test_finalGradeRowModel_returnsCorrectSuffixForPointsGrading() {
        let state = GradeState.make(
            gradingType: .points,
            pointsPossibleText: "100 pts",
            pointsPossibleAccessibilityText: "42 points",
            hasLateDeduction: false,
            score: 85,
            originalScoreWithoutMetric: "85",
            originalGradeWithoutMetric: nil,
            finalGradeWithoutMetric: "85",
            pointsDeductedText: "0 pts"
        )

        let result = state.finalGradeRowModel
        XCTAssertEqual(result.gradeText, "85")
        XCTAssertEqual(result.suffixText, "   / 100 pts")
        XCTAssertEqual(result.a11ySuffixText, "out of 42 points")
    }

    func test_finalGradeRowModel_returnsCorrectSuffixForPercentGrading() {
        let state = GradeState.make(
            gradingType: .percent,
            pointsPossibleText: "100 pts",
            pointsPossibleAccessibilityText: "42 points",
            hasLateDeduction: false,
            score: 85,
            originalScoreWithoutMetric: "85",
            originalGradeWithoutMetric: nil,
            finalGradeWithoutMetric: "85",
            pointsDeductedText: "0 pts"
        )

        let result = state.finalGradeRowModel
        XCTAssertEqual(result.gradeText, "85")
        XCTAssertEqual(result.suffixText, "   %")
        XCTAssertEqual(result.a11ySuffixText, "%")
    }

    func test_finalGradeRowModel_returnsCorrectSuffixForLetterGrading() {
        let state = GradeState.make(
            gradingType: .letter_grade,
            pointsPossibleText: "100 pts",
            hasLateDeduction: false,
            score: 87,
            originalScoreWithoutMetric: "87",
            originalGradeWithoutMetric: nil,
            finalGradeWithoutMetric: "B+",
            pointsDeductedText: "0 pts"
        )

        let result = state.finalGradeRowModel
        XCTAssertEqual(result.gradeText, "B+")
        XCTAssertEqual(result.a11yGradeText, "'B' +")
        XCTAssertEqual(result.suffixText, "")
    }

    func test_finalGradeRowModel_returnsCorrectSuffixForPassFailGrading() {
        let state = GradeState.make(
            gradingType: .pass_fail,
            pointsPossibleText: "100 pts",
            hasLateDeduction: false,
            score: 100,
            originalScoreWithoutMetric: "100",
            originalGradeWithoutMetric: nil,
            finalGradeWithoutMetric: "Complete",
            pointsDeductedText: "0 pts"
        )

        let result = state.finalGradeRowModel
        XCTAssertEqual(result.gradeText, "Complete")
        XCTAssertEqual(result.suffixText, "")
        XCTAssertEqual(result.a11ySuffixText, nil)
    }

    func test_finalGradeRowModel_handlesNilFinalGradeWithoutMetric() {
        let state = GradeState.make(
            gradingType: .points,
            pointsPossibleText: "100 pts",
            hasLateDeduction: false,
            score: 0,
            originalScoreWithoutMetric: nil,
            originalGradeWithoutMetric: nil,
            finalGradeWithoutMetric: nil,
            pointsDeductedText: "0 pts"
        )

        let result = state.finalGradeRowModel
        XCTAssertEqual(result.gradeText, "-")
        XCTAssertEqual(result.a11yGradeText, "None")
        XCTAssertEqual(result.suffixText, "   / 100 pts")
    }

    // MARK: - Private helpers

    private func makeViewModel(
        mainScheduler: AnySchedulerOf<DispatchQueue> = .immediate,
        sender: GradeSender? = nil,
        sayOnOtherPage: @escaping (String) -> Void = { _ in }
    ) -> SpeedGraderSubmissionGradesViewModel {
        let assignment = Assignment.make(from: .make(), in: databaseClient)
        let submission = Submission.make(from: .make(), in: databaseClient)
        return SpeedGraderSubmissionGradesViewModel(
            assignment: assignment,
            submission: submission,
            gradeInteractor: gradeInteractorMock,
            sender: sender,
            sayOnOtherPage: { line, _ in sayOnOtherPage(line) },
            mainScheduler: mainScheduler
        )
    }
}
