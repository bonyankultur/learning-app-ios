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

import TestsFoundation
import XCTest
import Combine
@testable import Core
@testable import Teacher

class RubricCriterionViewModelTests: TeacherTestCase {

    // MARK: - Properties

    private var viewModel: RubricCriterionViewModel!
    private var interactor: RubricGradingInteractorMock!
    private var cancellables = Set<AnyCancellable>()
    private var assignment: Assignment!

    // MARK: - Setup and Teardown

    override func setUp() {
        super.setUp()
        interactor = RubricGradingInteractorMock()
        assignment = Assignment.save(.make(), in: databaseClient, updateSubmission: false, updateScoreStatistics: false)
    }

    override func tearDown() {
        viewModel = nil
        interactor = nil
        cancellables.removeAll()
        super.tearDown()
    }

    // MARK: - Initialization Tests

    func test_init_withRangedCriterion_createsCorrectRatingViewModels() {
        let ratings: [APIRubricRating] = [.make(id: "rating1", points: 5), .make(id: "rating2", points: 10)]
        let criterion = CDRubricCriterion.save(.make(criterion_use_range: true, id: "criterion1", ratings: ratings), assignmentID: assignment.id, in: databaseClient)

        // When
        viewModel = RubricCriterionViewModel(criterion: criterion, isFreeFormCommentsEnabled: false, hideRubricPoints: false, interactor: interactor)

        // Then
        XCTAssertEqual(viewModel.ratingViewModels.count, 2)
        XCTAssertEqual(viewModel.ratingViewModels.first?.ratingPointsLowerBound, 0)
        XCTAssertEqual(viewModel.ratingViewModels.last?.ratingPointsLowerBound, 5)
    }

    // MARK: - Note that is not sent

    func test_keepNote_shouldBeThereAgainUntilItIsSent() {
        let makeDraft = { CommentDraft(assignmentID: "some assignment", userID: "some user", criterionID: "criterion1", env: self.environment) }
        makeDraft()?.keep("")
        viewModel = makeViewModel(points: [0, 1], noteDraft: makeDraft())
        XCTAssertEqual(viewModel.typedNote, nil)

        // WHEN the teacher types, and comes back to the student later
        viewModel.keepNote("some note")
        viewModel = makeViewModel(points: [0, 1], noteDraft: makeDraft())
        // THEN
        XCTAssertEqual(viewModel.typedNote, "some note")
        XCTAssertEqual(interactor.updatedComment?.comment, nil)

        // WHEN
        viewModel.updateComment("some note")
        // THEN it stays on the phone, because the server does not have it yet
        XCTAssertEqual(viewModel.typedNote, nil)
        XCTAssertEqual(makeDraft()?.text, "some note")

        // WHEN the page opens again, and the server has it
        interactor.assessmentsSubject.send(["criterion1": .init(comments: "some note")])
        viewModel = makeViewModel(points: [0, 1], noteDraft: makeDraft())
        // THEN
        XCTAssertEqual(viewModel.typedNote, nil)
        XCTAssertEqual(viewModel.hasEarlierNote, false)
        XCTAssertEqual(makeDraft()?.text, nil)
    }

    func test_noteOfClosedRow_shouldBeTheSavedNoteInOneLine() {
        viewModel = makeViewModel(points: [0, 1])
        XCTAssertEqual(viewModel.noteOfClosedRow, nil)

        // WHEN
        interactor.assessmentsSubject.send(["criterion1": .init(comments: " line 1\nline 2 ")])
        // THEN
        XCTAssertEqual(viewModel.noteOfClosedRow, "line 1 line 2")

        // WHEN another one is typed, its field is open
        viewModel.keepNote("some other note")
        // THEN
        XCTAssertEqual(viewModel.noteOfClosedRow, nil)
    }

    func test_init_whenTheServerHasAnotherNote_shouldShowBoth() {
        let draft = CommentDraft(assignmentID: "some assignment", userID: "some user", criterionID: "criterion1", env: environment)
        draft?.keep("note 1")
        interactor.assessmentsSubject.send(["criterion1": .init(comments: "note 2")])

        viewModel = makeViewModel(points: [0, 1], noteDraft: draft)

        XCTAssertEqual(viewModel.userComment, "note 2")
        XCTAssertEqual(viewModel.typedNote, "note 1")
        XCTAssertEqual(viewModel.hasEarlierNote, true)
        draft?.keep("")
    }

    func test_init_whenANoteIsOnItsWay_shouldKeepItsDraft() {
        let draft = CommentDraft(assignmentID: "some assignment", userID: "some user", criterionID: "criterion1", env: environment)
        draft?.keep("some note")
        interactor.assessmentsSubject.send(["criterion1": .init(comments: "some note")])
        interactor.isSaving.send(true)

        viewModel = makeViewModel(points: [0, 1], noteDraft: draft)

        XCTAssertEqual(viewModel.typedNote, nil)
        XCTAssertEqual(draft?.text, "some note")
        draft?.keep("")
    }

    func test_keepNote_whenItIsTheSavedOne_shouldNotCount() {
        viewModel = makeViewModel(points: [0, 1])
        interactor.assessmentsSubject.send(["criterion1": .init(comments: "some note")])

        viewModel.keepNote("some note ")
        XCTAssertEqual(viewModel.typedNote, nil)

        viewModel.keepNote("some note 2")
        XCTAssertEqual(viewModel.typedNote, "some note 2")
    }

    // MARK: - Two steps

    func test_hasTwoShortSteps() {
        // WHEN the steps are 0 and 1
        XCTAssertEqual(makeViewModel(points: [0, 1]).hasTwoShortSteps, true)

        // WHEN there are more, or longer numbers
        XCTAssertEqual(makeViewModel(points: [0, 1, 2]).hasTwoShortSteps, false)
        XCTAssertEqual(makeViewModel(points: [0, 0.5]).hasTwoShortSteps, false)

        // WHEN the matrix has no points, or no steps to choose
        XCTAssertEqual(makeViewModel(points: [0, 1], hideRubricPoints: true).hasTwoShortSteps, false)
        XCTAssertEqual(makeViewModel(points: [0, 1], isFreeFormCommentsEnabled: true).hasTwoShortSteps, false)
    }

    func test_hasPointsOfAStep_whenTheTeacherHasWrittenOtherPoints_shouldBeFalse() {
        viewModel = makeViewModel(points: [0, 1])
        XCTAssertEqual(viewModel.hasPointsOfAStep, true)

        interactor.assessmentsSubject.send(["criterion1": .init(points: 1)])
        XCTAssertEqual(viewModel.hasPointsOfAStep, true)

        interactor.assessmentsSubject.send(["criterion1": .init(points: 0.5)])
        XCTAssertEqual(viewModel.hasPointsOfAStep, false)
    }

    // MARK: - Points from the field

    func test_setPointsFromTextField_whenWrittenInSwedish_shouldSendTheNumber() {
        let swedish = Locale(identifier: "sv_SE")
        viewModel = makeViewModel(points: [0, 5])

        // WHEN
        viewModel.setPointsFromTextField("2,5", locale: swedish)
        // THEN
        XCTAssertEqual(interactor.selectedRating?.points, 2.5)
        XCTAssertEqual(interactor.selectedRating?.ratingId, APIRubricAssessment.customRatingId)

        // WHEN
        viewModel.setPointsFromTextField("0,5", locale: swedish)
        // THEN
        XCTAssertEqual(interactor.selectedRating?.points, 0.5)
        XCTAssertEqual(interactor.criterionIdForClearedRating, nil)
    }

    func test_setPointsFromTextField_whenEmpty_shouldTakeThePointsAway() {
        viewModel = makeViewModel(points: [0, 5])

        viewModel.setPointsFromTextField("")

        XCTAssertEqual(interactor.criterionIdForClearedRating, "criterion1")
        XCTAssertEqual(interactor.selectedRating?.points, nil)
    }

    func test_setPointsFromTextField_whenItIsNoNumber_shouldSayIt() {
        viewModel = makeViewModel(points: [0, 5])

        viewModel.setPointsFromTextField("2,,5")

        XCTAssertEqual(viewModel.isShowingErrorAlert, true)
        XCTAssertEqual(viewModel.errorAlertViewModel.message, "\"2,,5\" is not a valid grade.")
        XCTAssertEqual(interactor.selectedRating?.points, nil)
        XCTAssertEqual(interactor.criterionIdForClearedRating, nil)
    }

    func test_sendAgainIfNotSaved_shouldAskTheInteractor() {
        viewModel = makeViewModel(points: [0, 5])

        viewModel.sendAgainIfNotSaved()

        XCTAssertEqual(interactor.sendAgainCount, 1)
    }

    func test_stepTapCount_shouldCountOnlyTheTapsOfTheTeacher() {
        viewModel = makeViewModel(points: [0, 5])

        // WHEN
        interactor.assessmentsSubject.send(["criterion1": .init(points: 5)])
        // THEN
        XCTAssertEqual(viewModel.stepTapCount, 0)

        // WHEN
        viewModel.ratingViewModels.first?.isSelected = true
        // THEN
        XCTAssertEqual(viewModel.stepTapCount, 1)
    }

    private func makeViewModel(
        points: [Double],
        hideRubricPoints: Bool = false,
        isFreeFormCommentsEnabled: Bool = false,
        noteDraft: CommentDraft? = nil
    ) -> RubricCriterionViewModel {
        let ratings = points.map { APIRubricRating.make(id: ID("rating\($0)"), points: $0) }
        let criterion = CDRubricCriterion.save(
            .make(criterion_use_range: false, id: "criterion1", ratings: ratings),
            assignmentID: assignment.id,
            in: databaseClient
        )
        return RubricCriterionViewModel(
            criterion: criterion,
            isFreeFormCommentsEnabled: isFreeFormCommentsEnabled,
            hideRubricPoints: hideRubricPoints,
            interactor: interactor,
            noteDraft: noteDraft
        )
    }

    // MARK: - State Update Tests

    func test_updateUserValues_updatesPublishedProperties() {
        let criterion = CDRubricCriterion.save(.make(id: "criterion1"), assignmentID: assignment.id, in: databaseClient)
        viewModel = RubricCriterionViewModel(criterion: criterion, isFreeFormCommentsEnabled: false, hideRubricPoints: false, interactor: interactor)

        let assessmentMap: APIRubricAssessmentMap = [
            "criterion1": .init(comments: "comment", points: 8.0, rating_id: "rating1")
        ]

        // When
        interactor.assessmentsSubject.send(assessmentMap)

        // Then
        XCTAssertEqual(viewModel.userComment, "comment")
        XCTAssertEqual(viewModel.userPoints, 8.0)
        XCTAssertEqual(viewModel.userRatingId, "rating1")
    }

    func test_shouldShowNote_shouldBeTrueOnlyIfPupilsHaveALogin() {
        let criterion = CDRubricCriterion.save(.make(id: "criterion1"), assignmentID: assignment.id, in: databaseClient)
        viewModel = RubricCriterionViewModel(criterion: criterion, isFreeFormCommentsEnabled: false, hideRubricPoints: false, interactor: interactor)
        XCTAssertEqual(viewModel.shouldShowNote, true)

        useSchool(["pupils": false])

        XCTAssertEqual(viewModel.shouldShowNote, false)
    }

    func test_showRubricRatings() {
        let criterion = CDRubricCriterion.save(.make(id: "criterion1"), assignmentID: assignment.id, in: databaseClient)

        // When
        viewModel = RubricCriterionViewModel(
            criterion: criterion,
            isFreeFormCommentsEnabled: false,
            hideRubricPoints: false,
            interactor: interactor
        )

        // Then
        XCTAssertTrue(viewModel.shouldShowRubricRatings)

        // When
        viewModel = RubricCriterionViewModel(
            criterion: criterion,
            isFreeFormCommentsEnabled: true,
            hideRubricPoints: false,
            interactor: interactor
        )

        // Then
        XCTAssertFalse(viewModel.shouldShowRubricRatings)
    }

    // MARK: - State Update Tests

    func test_saving() {
        let criterion = CDRubricCriterion.save(.make(id: "criterion1"), assignmentID: assignment.id, in: databaseClient)
        viewModel = RubricCriterionViewModel(criterion: criterion, isFreeFormCommentsEnabled: false, hideRubricPoints: false, interactor: interactor)

        // When
        interactor.isSaving.send(true)

        // Then
        XCTAssertTrue(viewModel.isSaving.value)

        // When
        interactor.isSaving.send(false)

        // Then
        XCTAssertFalse(viewModel.isSaving.value)
    }

    func test_textual_properties() {
        // Given
        let criterion = CDRubricCriterion
            .save(
                .make(
                    description: "short desc 111",
                    id: "criterion1",
                    long_description: "long desc 22",
                    points: 7.0
                ),
                assignmentID: assignment.id,
                in: databaseClient
            )

        // When
        viewModel = RubricCriterionViewModel(
            criterion: criterion,
            isFreeFormCommentsEnabled: false,
            hideRubricPoints: false,
            interactor: interactor
        )

        // Then
        XCTAssertEqual(viewModel.title, "short desc 111")
        XCTAssertEqual(viewModel.longDescription, "long desc 22")
        XCTAssertEqual(viewModel.pointsPossibleText, String.format(pts: 7.0))
        XCTAssertEqual(viewModel.pointsPossibleAccessibilityText, String.format(points: 7.0))
    }

    func test_update_calling() {
        // Given
        let criterion = CDRubricCriterion
            .save(
                .make(
                    description: "short desc 111",
                    id: "criterion345",
                    long_description: "long desc 22",
                    points: 7.0
                ),
                assignmentID: assignment.id,
                in: databaseClient
            )

        viewModel = RubricCriterionViewModel(
            criterion: criterion,
            isFreeFormCommentsEnabled: false,
            hideRubricPoints: false,
            interactor: interactor
        )

        // When
        viewModel.updateComment("new comment 11")

        // Then
        XCTAssertEqual(interactor.updatedComment?.comment, "new comment 11")
        XCTAssertEqual(interactor.updatedComment?.criterionId, "criterion345")

        // When
        viewModel.updateCustomRating(4.5)

        // Then
        XCTAssertEqual(interactor.selectedRating?.criterionId, "criterion345")
        XCTAssertEqual(interactor.selectedRating?.points, 4.5)
    }
}
