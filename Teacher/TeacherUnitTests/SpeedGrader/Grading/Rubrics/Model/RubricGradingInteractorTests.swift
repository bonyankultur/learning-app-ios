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
@testable import Core
@testable import Teacher

class RubricGradingInteractorTests: TeacherTestCase {

    // MARK: - Properties

    private var testData = (
        courseId: "course_1",
        assignmentId: "assignment_1",
        userId: "user_1",
        submissionId: "submission_1"
    )

    private var interactor: RubricGradingInteractorLive!
    private var assignment: Assignment!
    private var submission: Submission!
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Setup and Teardown

    override func setUp() {
        super.setUp()

        assignment = Assignment.make(
            from: .make(
                course_id: ID(testData.courseId),
                id: ID(testData.assignmentId),
                rubric: [
                    .make(description: "Criterion 1", id: "criterion_1", points: 10.0),
                    .make(description: "Criterion 2", id: "criterion_2", points: 5.0, ratings: [
                        .make(id: "r0", points: 0),
                        .make(id: "r4", points: 4)
                    ]),
                    .make(description: "Criterion 3", id: "criterion_3", ignore_for_scoring: true, points: 15.0)
                ],
                use_rubric_for_grading: true
            ),
            in: databaseClient
        )
        assignment.id = testData.assignmentId
        assignment.courseID = testData.courseId

        submission = Submission.make(
            from: .make(
                id: testData.submissionId,
                rubric_assessment: [
                    "criterion_1": .init(
                        comments: "comment",
                        points: 5
                    )
                ],
                user_id: testData.userId
            ),
            in: databaseClient
        )
        submission.userID = testData.userId

        interactor = RubricGradingInteractorLive(assignment: assignment, submission: submission, env: environment)
    }

    override func tearDown() {
        interactor = nil
        assignment = nil
        submission = nil
        cancellables.removeAll()
        RubricGradingInteractorLive.matricesToRead = []
        super.tearDown()
    }

    // MARK: - Initialization Tests

    func test_initialState_calculatesTotalScoreCorrectly() {
        XCTAssertEqual(interactor.totalRubricScore.value, 5.0)
    }

    func test_initialState_setsAssessmentsFromSubmission() {
        let expectation = expectation(description: "Assessments are published on init")
        interactor.assessments
            .sink { assessments in
                XCTAssertEqual(assessments["criterion_1"]?.points, 5)
                XCTAssertEqual(assessments["criterion_1"]?.comments, "comment")
                expectation.fulfill()
            }
            .store(in: &cancellables)
        waitForExpectations(timeout: 1.0)
    }

    func test_initialState_setsIsRubricScoreAvailable() {
        XCTAssertTrue(interactor.isRubricScoreAvailable.value)
    }

    func test_initialState_isRubricScoreAvailable_whenNoInitialScore() {
        submission = Submission.make(from: .make(rubric_assessment: [:]))
        interactor = RubricGradingInteractorLive(assignment: assignment, submission: submission, env: environment)
        XCTAssertFalse(interactor.isRubricScoreAvailable.value)
    }

    func test_initialState_isRubricScoreAvailable_whenUseRubricForGradingIsFalse() {
        assignment = Assignment.make(from: .make(use_rubric_for_grading: false))
        interactor = RubricGradingInteractorLive(assignment: assignment, submission: submission, env: environment)
        XCTAssertFalse(interactor.isRubricScoreAvailable.value)
    }

    // MARK: - Functionality Tests

    func test_clearRating_removesPointsButKeepsComment() {
        interactor.clearRating(criterionId: "criterion_1")

        let expectation = expectation(description: "Rating is cleared but comment is kept")
        interactor.assessments
            .sink { assessments in
                XCTAssertNil(assessments["criterion_1"]?.points)
                XCTAssertEqual(assessments["criterion_1"]?.comments, "comment")
                expectation.fulfill()
            }
            .store(in: &cancellables)

        waitForExpectations(timeout: 1.0)
        XCTAssertEqual(interactor.totalRubricScore.value, 0.0)
    }

    func test_selectRating_updatesPointsAndRatingId() {
        interactor.selectRating(criterionId: "criterion_2", points: 3.0, ratingId: "rating_2")

        let expectation = expectation(description: "Rating is selected")
        interactor.assessments
            .sink { assessments in
                // We only care about the latest value
                if assessments["criterion_2"]?.points == 3.0 {
                    XCTAssertEqual(assessments["criterion_2"]?.rating_id, "rating_2")
                    expectation.fulfill()
                }
            }
            .store(in: &cancellables)

        waitForExpectations(timeout: 1.0)
        XCTAssertEqual(interactor.totalRubricScore.value, 8.0)
    }

    func test_updateComment_changesCommentButPreservesPoints() {
        interactor.updateComment(criterionId: "criterion_1", comment: "updated comment")

        let expectation = expectation(description: "Comment is updated")
        interactor.assessments
            .sink { assessments in
                if assessments["criterion_1"]?.comments == "updated comment" {
                    XCTAssertEqual(assessments["criterion_1"]?.points, 5)
                    expectation.fulfill()
                }
            }
            .store(in: &cancellables)

        waitForExpectations(timeout: 1.0)
    }

    func test_hasAssessmentUserComment_returnsCorrectly() {
        XCTAssertTrue(interactor.hasAssessmentUserComment(criterionId: "criterion_1"))
        XCTAssertFalse(interactor.hasAssessmentUserComment(criterionId: "criterion_2"))
    }

    func test_totalRubricScore_ignoresCriteriaWithIgnoreForScoring() {
        interactor.selectRating(criterionId: "criterion_2", points: 5.0, ratingId: "rating_x")
        interactor.selectRating(criterionId: "criterion_3", points: 10.0, ratingId: "rating_y")

        XCTAssertEqual(interactor.totalRubricScore.value, 10.0)
    }

    // MARK: - Grade Upload Tests

    func test_uploadGrades_setsIsSavingToTrue() {
        let expectation = expectation(description: "isSaving becomes true during upload")
        interactor.isSaving
            .first(where: { $0 == true })
            .sink { _ in
                expectation.fulfill()
            }
            .store(in: &cancellables)

        interactor.selectRating(criterionId: "criterion_2", points: 1.0, ratingId: "r1")

        waitForExpectations(timeout: 1.0)
    }

    func test_uploadGrades_success_setsIsSavingToFalse() {
        let expectation = expectation(description: "isSaving becomes false after successful upload")
        interactor.isSaving
            .dropFirst(2)
            .sink { isSaving in
                XCTAssertFalse(isSaving)
                expectation.fulfill()
            }
            .store(in: &cancellables)

        let updatedAssessments: APIRubricAssessmentMap = [
            "criterion_1": .init(comments: "comment", points: 5),
            "criterion_2": .init(points: 1.0, rating_id: "r1")
        ]

        let request = GradeSubmission(courseID: assignment.courseID, assignmentID: assignment.id, userID: submission.userID, rubricAssessment: updatedAssessments)
        api.mock(request, value: nil)

        interactor.selectRating(criterionId: "criterion_2", points: 1.0, ratingId: "r1")

        waitForExpectations(timeout: 1.0)
    }

    func test_uploadGrades_failure_sendsErrorAndSetsIsSavingToFalse() {
        let errorExpectation = expectation(description: "showSaveError sends an error on failure")
        let savingExpectation = expectation(description: "isSaving becomes false after failed upload")
        let expectedError = NSError(domain: "TestError", code: 123, userInfo: nil)
        interactor.page = self

        interactor.showSaveError
            .sink { error in
                XCTAssertEqual(error as NSError, expectedError)
                errorExpectation.fulfill()
            }
            .store(in: &cancellables)

        interactor.isSaving
            .dropFirst(2)
            .sink { isSaving in
                XCTAssertFalse(isSaving)
                savingExpectation.fulfill()
            }
            .store(in: &cancellables)

        let updatedAssessments: APIRubricAssessmentMap = [
            "criterion_1": .init(comments: "comment", points: 5),
            "criterion_2": .init(points: 1.0, rating_id: "r1")
        ]
        let request = GradeSubmission(courseID: assignment.courseID, assignmentID: assignment.id, userID: submission.userID, rubricAssessment: updatedAssessments)
        api.mock(request, error: expectedError)

        interactor.selectRating(criterionId: "criterion_2", points: 1.0, ratingId: "r1")

        waitForExpectations(timeout: 1.0)
    }

    func test_uploadGrades_assessmentChangedDuringUpload_startsNewUpload() {
        let expectation = expectation(description: "isSaving sequence should be true, false, true, false")
        var savingStates: [Bool] = []
        interactor.isSaving
            .dropFirst()
            .sink { isSaving in
                savingStates.append(isSaving)
                if savingStates == [true, false, true, false] {
                    expectation.fulfill()
                }
            }
            .store(in: &cancellables)

        let firstAssessments: APIRubricAssessmentMap = [
            "criterion_1": .init(comments: "comment", points: 5),
            "criterion_2": .init(points: 2.0, rating_id: "r2")
        ]
        let request1 = GradeSubmission(courseID: assignment.courseID, assignmentID: assignment.id, userID: submission.userID, rubricAssessment: firstAssessments)
        let mock1 = api.mock(request1, value: nil)
        mock1.suspend()

        let secondAssessments: APIRubricAssessmentMap = [
            "criterion_1": .init(comments: "another comment", points: 5),
            "criterion_2": .init(points: 2.0, rating_id: "r2")
        ]
        let request2 = GradeSubmission(courseID: assignment.courseID, assignmentID: assignment.id, userID: submission.userID, rubricAssessment: secondAssessments)
        api.mock(request2, value: nil)

        interactor.selectRating(criterionId: "criterion_2", points: 2.0, ratingId: "r2")

        interactor.updateComment(criterionId: "criterion_1", comment: "another comment")

        mock1.resume()

        waitForExpectations(timeout: 2.0)
    }

    // MARK: - After the page has closed

    func test_choices_whenThePageClosesDuringTheFirstUpload_shouldAllGoOut() {
        let uploads = mockUploads()
        choose(3)
        XCTAssertEqual(uploads.bodies.count, 0)

        // WHEN
        interactor = nil
        uploads.resume()
        drainMainQueue()

        // THEN
        XCTAssertEqual(uploads.bodies.last?.filter { $0.value.points == 1 }.keys.sorted(), ["criterion_1", "criterion_2", "criterion_3"])
    }

    func test_choices_whenTheyFailAfterThePageHasClosed_shouldSayItOnAnotherPage() {
        mockServer([:])
        let uploads = mockUploads(error: NSError.internalError())
        var lines: [String] = []
        interactor.showOnOtherPage = { lines.append($0) }

        // WHEN the page is there
        var page: NSObject? = NSObject()
        interactor.page = page
        choose(1)
        uploads.resume()
        drainMainQueue()
        // THEN it says it itself
        XCTAssertEqual(lines, [])

        // WHEN
        uploads.suspend()
        choose(2)
        page = nil
        interactor = nil
        uploads.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(lines, ["The rubric for a student was not saved."])
        XCTAssertNil(page)
    }

    func test_sender_whileChoicesWait_shouldBeTheSameForAPageThatOpensAgain() {
        let uploads = mockUploads()
        interactor = .sender(assignment: assignment, submission: submission, env: environment)
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)
        choose(2)

        // WHEN the teacher goes away and comes back
        let first = interactor
        interactor = .sender(assignment: assignment, submission: submission, env: environment)
        // THEN the page knows the choices, and one sender sends them in their order
        XCTAssertEqual(interactor === first, true)
        XCTAssertEqual(interactor.totalRubricScore.value, 2)
        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)

        // WHEN
        choose(3)
        uploads.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.count, 2)
        XCTAssertEqual(uploads.bodies.last?.filter { $0.value.points == 1 }.count, 3)
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)
        let next = RubricGradingInteractorLive.sender(assignment: assignment, submission: submission, env: environment)
        XCTAssertEqual(next === first, false)
    }

    func test_sender_shouldNotBeSharedByTwoStudents() {
        let uploads = mockUploads()
        interactor = .sender(assignment: assignment, submission: submission, env: environment)
        choose(1)

        let other = Submission.make(from: .make(id: "some other submission", user_id: "some other user"), in: databaseClient)
        let otherSender = RubricGradingInteractorLive.sender(assignment: assignment, submission: other, env: environment)

        XCTAssertEqual(otherSender === interactor, false)
        uploads.resume()
    }

    func test_note_shouldStayOnThePhoneUntilTheServerHasIt() {
        let draft = CommentDraft(assignmentID: assignment.id, userID: submission.userID, criterionID: "criterion_1", env: environment)
        draft?.keep("some note")

        // WHEN it does not arrive
        mockServer([:])
        mockUploads(error: NSError.internalError()).resume()
        interactor.updateComment(criterionId: "criterion_1", comment: "some note")
        drainMainQueue()
        // THEN
        XCTAssertEqual(draft?.text, "some note")

        // WHEN
        mockUploads().resume()
        interactor.updateComment(criterionId: "criterion_1", comment: "some note")
        drainMainQueue()
        // THEN
        XCTAssertEqual(draft?.text, nil)
    }

    func test_matrixNotSavedLine_shouldNameTheStudentIfTheTeacherMayKnowIt() {
        submission.user = User.save(.make(name: "Firstname Lastname"), in: databaseClient)
        XCTAssertEqual(submission.matrixNotSavedLine(assignment: assignment), "The rubric for Firstname Lastname was not saved.")
        XCTAssertEqual(submission.gradeNotSavedLine(assignment: assignment), "The grade for Firstname Lastname was not saved.")

        assignment.anonymizeStudents = true
        XCTAssertEqual(submission.matrixNotSavedLine(assignment: assignment), "The rubric for a student was not saved.")
        XCTAssertEqual(submission.gradeNotSavedLine(assignment: assignment), "The grade for a student was not saved.")
    }

    func test_choices_whenAnotherPersonComesDuringTheUpload_shouldNotGoOutInTheirName() {
        let uploads = mockUploads()
        choose(2)

        environment.currentSession = .make(userID: "some other id")
        interactor = nil
        uploads.resume()
        drainMainQueue()

        // The first one was on its way already.
        XCTAssertEqual(uploads.bodies.count, 1)
    }

    func test_choice_whenAnotherPersonHasLoggedIn_shouldNotGoOutAndNameNobody() {
        submission.user = User.save(.make(name: "Firstname Lastname"), in: databaseClient)
        interactor = RubricGradingInteractorLive(assignment: assignment, submission: submission, env: environment)
        let uploads = mockUploads()
        uploads.resume()
        var lines: [String] = []
        interactor.showOnOtherPage = { lines.append($0) }

        environment.currentSession = .make(userID: "some other id")
        choose(1)
        drainMainQueue()

        XCTAssertEqual(uploads.bodies.count, 0)
        XCTAssertEqual(lines, ["The rubric for a student was not saved."])
    }

    func test_choices_whenThePersonComesBackBeforeTheAnswer_shouldNotGoOut() {
        let uploads = mockUploads()
        let session = environment.currentSession
        choose(2)

        environment.currentSession = .make(userID: "some other id")
        environment.currentSession = session
        uploads.resume()
        drainMainQueue()

        XCTAssertEqual(uploads.bodies.count, 1)
        XCTAssertEqual(interactor.isSaving.value, false)
    }

    // MARK: - The matrix of the server

    /// The server replaces the whole matrix with each one that it gets. What is not in it loses its points and its note.
    func test_choice_shouldGoOutWithAllOtherPointsAndNotes() {
        submission = Submission.make(
            from: makeAnswer(attempt: 7, matrix: [
                "criterion_1": .init(comments: "note 1", points: 5, rating_id: "r5"),
                "criterion_2": .init(comments: "only a note"),
                "criterion_3": .init(comments: "note 3", points: 2.5),
                "not on the page": .init(comments: "note 4", points: 3, rating_id: "r3")
            ]),
            in: databaseClient
        )
        interactor = RubricGradingInteractorLive(assignment: assignment, submission: submission, env: environment)
        let uploads = mockUploads()
        uploads.resume()

        // WHEN
        interactor.selectRating(criterionId: "criterion_1", points: 1, ratingId: "r1")
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.last, [
            "criterion_1": .init(comments: "note 1", points: 1, rating_id: "r1"),
            "criterion_2": .init(comments: "only a note"),
            "criterion_3": .init(comments: "note 3", points: 2.5),
            "not on the page": .init(comments: "note 4", points: 3, rating_id: "r3")
        ])

        // WHEN
        interactor.updateComment(criterionId: "criterion_3", comment: "other note")
        interactor.clearRating(criterionId: "criterion_1")
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.last, [
            "criterion_1": .init(comments: "note 1"),
            "criterion_2": .init(comments: "only a note"),
            "criterion_3": .init(comments: "other note", points: 2.5),
            "not on the page": .init(comments: "note 4", points: 3, rating_id: "r3")
        ])
    }

    /// The server gives a criterion with only a note the id of the step with 0 points.
    func test_note_whenTheServerNamesTheStepWithZeroPoints_shouldNotBeAChoice() throws {
        let onlyANote: APIRubricAssessmentMap = ["criterion_2": .init(comments: "only a note", rating_id: "r0")]
        submission = Submission.make(from: makeAnswer(attempt: 7, matrix: onlyANote), in: databaseClient)
        interactor = RubricGradingInteractorLive(assignment: assignment, submission: submission, env: environment)
        let step = try makeStep("r0")
        XCTAssertEqual(step.isSelected, false)
        XCTAssertEqual(interactor.isRubricScoreAvailable.value, false)

        // WHEN
        let uploads = mockUploads()
        uploads.resume()
        choose(1)
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.last?["criterion_2"], APIRubricAssessment(comments: "only a note"))

        // WHEN it comes with a read
        mockUploads(error: NSError.internalError()).resume()
        interactor.page = self
        mockServer(onlyANote)
        choose(1)
        drainMainQueue()
        // THEN
        XCTAssertEqual(interactor.savedNote(criterionId: "criterion_2"), "only a note")
        XCTAssertEqual(step.isSelected, false)

        // WHEN
        let laterUploads = mockUploads()
        laterUploads.resume()
        choose(1)
        drainMainQueue()
        // THEN
        XCTAssertEqual(laterUploads.bodies.last?["criterion_2"], APIRubricAssessment(comments: "only a note"))
    }

    func test_sender_whenAPageOpensAgainAfterAnError_shouldHaveTheMatrixOfTheServer() {
        mockServer(["criterion_1": .init(points: 7), "criterion_2": .init(points: 4)])
        let uploads = mockUploads(error: NSError.internalError())
        interactor.showOnOtherPage = { _ in }
        choose(1)
        interactor = nil

        // WHEN
        uploads.resume()
        drainMainQueue()
        interactor = .sender(assignment: assignment, submission: submission, env: environment)

        // THEN
        XCTAssertEqual(interactor.totalRubricScore.value, 11)
        XCTAssertEqual(uploads.bodies.count, 1)
    }

    func test_choices_afterAnError_shouldGoOutWithTheMatrixOfTheServer() {
        interactor.page = self
        mockServer(["criterion_1": .init(comments: "newer note", points: 7), "criterion_2": .init(points: 4)])

        // WHEN
        mockUploads(error: NSError.internalError()).resume()
        choose(1)
        drainMainQueue()
        // THEN the choice that is not saved stays on the page
        XCTAssertEqual(interactor.totalRubricScore.value, 5)

        // WHEN
        let uploads = mockUploads()
        uploads.resume()
        interactor.selectRating(criterionId: "criterion_3", points: 3, ratingId: "r3")
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.count, 1)
        XCTAssertEqual(uploads.bodies.last?.mapValues(\.points), ["criterion_1": 1, "criterion_2": 4, "criterion_3": 3])
        XCTAssertEqual(uploads.bodies.last?["criterion_1"]?.comments, "newer note")
    }

    func test_sendAgainIfNotSaved_shouldSendOnlyWhatTheServerDoesNotHave() {
        interactor.page = self
        mockServer(["criterion_2": .init(points: 4)])

        // WHEN the server has it all
        let first = mockUploads()
        first.resume()
        interactor.sendAgainIfNotSaved()
        drainMainQueue()
        // THEN
        XCTAssertEqual(first.bodies.count, 0)

        // WHEN a save has failed, and the page still shows the choice
        mockUploads(error: NSError.internalError()).resume()
        choose(1)
        drainMainQueue()
        XCTAssertEqual(interactor.isSaving.value, false)
        let second = mockUploads()
        second.resume()
        interactor.sendAgainIfNotSaved()
        drainMainQueue()
        // THEN
        XCTAssertEqual(second.bodies.count, 1)
        XCTAssertEqual(second.bodies.last?["criterion_1"]?.points, 1)
        XCTAssertEqual(second.bodies.last?["criterion_2"]?.points, 4)

        // WHEN it is saved now
        interactor.sendAgainIfNotSaved()
        drainMainQueue()
        // THEN
        XCTAssertEqual(second.bodies.count, 1)
    }

    func test_takeBackUnsaved_whenThePageGoesAwayDuringTheError_shouldLeaveOnlyWhatTheServerHas() {
        interactor.page = self
        interactor.showSaveError.sink { [unowned self] _ in interactor.takeBackUnsaved() }.store(in: &cancellables)
        let server = mockServer(["criterion_2": .init(points: 4)])
        server.suspend()
        mockUploads(error: NSError.internalError()).resume()
        choose(1)
        drainMainQueue()

        // WHEN a page opens before the server has answered
        let opened = RubricGradingInteractorLive.sender(assignment: assignment, submission: submission, env: environment)
        // THEN it shows the points from before the choice
        XCTAssertEqual(opened === interactor, true)
        XCTAssertEqual(opened.totalRubricScore.value, 5)

        // WHEN
        server.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(opened.totalRubricScore.value, 4)
    }

    func test_didReadError_shouldShowWhatTheServerHasAndNotSendTheChoiceWithTheNextNote() {
        interactor.page = self
        mockServer(["criterion_2": .init(points: 4)])
        mockUploads(error: NSError.internalError()).resume()
        choose(1)
        drainMainQueue()
        XCTAssertEqual(interactor.totalRubricScore.value, 5)

        // WHEN
        interactor.didReadError()
        // THEN
        XCTAssertEqual(interactor.totalRubricScore.value, 4)

        // WHEN
        let uploads = mockUploads()
        uploads.resume()
        interactor.updateComment(criterionId: "criterion_2", comment: "new note")
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.count, 1)
        XCTAssertEqual(uploads.bodies.last?["criterion_1"]?.points, nil)
        XCTAssertEqual(uploads.bodies.last?["criterion_2"]?.points, 4)
        XCTAssertEqual(uploads.bodies.last?["criterion_2"]?.comments, "new note")
    }

    func test_didReadError_beforeTheServerIsReadAgain_shouldEndWithItsMatrix() {
        interactor.page = self
        let server = mockServer(["criterion_2": .init(points: 4)])
        server.suspend()
        mockUploads(error: NSError.internalError()).resume()
        choose(1)
        drainMainQueue()

        // WHEN
        interactor.didReadError()
        // THEN it shows the points from before the choice
        XCTAssertEqual(interactor.totalRubricScore.value, 5)

        // WHEN
        server.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(interactor.totalRubricScore.value, 4)
    }

    func test_didReadError_whileANewerChoiceIsOnItsWay_shouldKeepIt() {
        interactor.page = self
        mockServer(["criterion_2": .init(points: 4)])
        mockUploads(error: NSError.internalError()).resume()
        choose(1)
        drainMainQueue()
        let uploads = mockUploads()
        interactor.selectRating(criterionId: "criterion_2", points: 1, ratingId: "r2")

        interactor.didReadError()
        uploads.resume()
        drainMainQueue()

        XCTAssertEqual(uploads.bodies.last?["criterion_2"]?.points, 1)
        XCTAssertEqual(interactor.totalRubricScore.value, 2)
    }

    func test_sendAgainIfNotSaved_whileAChoiceIsOnItsWay_shouldNotSendItTwice() {
        let uploads = mockUploads()
        choose(1)

        interactor.sendAgainIfNotSaved()
        uploads.resume()
        drainMainQueue()

        XCTAssertEqual(uploads.bodies.count, 1)
    }

    /// In the app each answer comes later, and never during the tap.
    func test_matrixOfTheServer_whenTheAnswersComeLater_shouldBeOnThePage() {
        let server = mockServer(["criterion_1": .init(points: 1), "criterion_2": .init(points: 4)], attempt: 42)
        server.suspend()
        let uploads = mockUploads(answer: makeAnswer(attempt: 42))
        choose(1)
        XCTAssertEqual(interactor.totalRubricScore.value, 1)

        // WHEN the student has handed in again
        uploads.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(server.queue.count, 1)
        XCTAssertEqual(interactor.isSaving.value, true)

        // WHEN
        server.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(interactor.totalRubricScore.value, 5)
        XCTAssertEqual(interactor.isSaving.value, false)
    }

    func test_assessments_whenTheAnswerComesDuringTheTap_shouldEndWithTheMatrixOfTheServer() {
        interactor.page = self
        mockServer(["criterion_2": .init(points: 4)])
        mockUploads(error: NSError.internalError()).resume()
        // Many, because the order in which they hear of a change is not fixed.
        var last: [Int: APIRubricAssessmentMap] = [:]
        for number in 1...20 {
            interactor.assessments.sink { last[number] = $0 }.store(in: &cancellables)
        }

        choose(1)
        drainMainQueue()

        XCTAssertEqual(last.values.filter { $0["criterion_2"]?.points == 4 }.count, 20)
    }

    func test_choices_whenTheServerCannotBeReadAfterAnError_shouldNotGoOut() {
        interactor.page = self
        var errorCount = 0
        interactor.showSaveError.sink { _ in errorCount += 1 }.store(in: &cancellables)
        mockServer([:], error: NSError.internalError())
        mockUploads(error: NSError.internalError()).resume()
        choose(1)
        drainMainQueue()
        XCTAssertEqual(errorCount, 1)

        // WHEN
        let uploads = mockUploads()
        uploads.resume()
        choose(1)
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.count, 0)
        XCTAssertEqual(errorCount, 2)
        XCTAssertEqual(interactor.isSaving.value, false)

        // WHEN
        mockServer(["criterion_2": .init(points: 4)])
        choose(1)
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.count, 1)
        XCTAssertEqual(uploads.bodies.last?["criterion_2"]?.points, 4)
        XCTAssertEqual(errorCount, 2)
    }

    func test_choices_whenTheStudentHasHandedInAgain_shouldGetTheMatrixOfTheServer() {
        mockServer([
            "criterion_1": .init(points: 1),
            "criterion_2": .init(comments: "note 2", points: 4),
            "not on the page": .init(points: 3)
        ], attempt: 42)
        choose(1)
        drainMainQueue()
        XCTAssertEqual(interactor.totalRubricScore.value, 1)

        // WHEN the phone does not have the attempt of the answer
        mockUploads(answer: makeAnswer(attempt: 42)).resume()
        choose(1)
        drainMainQueue()

        // THEN
        XCTAssertEqual(interactor.totalRubricScore.value, 5)
        XCTAssertEqual(interactor.isSaving.value, false)
        let attempts: [Submission] = databaseClient.fetch(NSPredicate(format: "%K == 42", #keyPath(Submission.attempt)))
        XCTAssertEqual(attempts.first?.rubricAssessments?["criterion_2"]?.points, 4)

        // WHEN a page opens again, and the list still has the old attempt
        interactor = .sender(assignment: assignment, submission: submission, env: environment)
        let uploads = mockUploads()
        uploads.resume()
        interactor.selectRating(criterionId: "criterion_3", points: 3, ratingId: "r3")
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.count, 1)
        XCTAssertEqual(uploads.bodies.last?.mapValues(\.points), ["criterion_1": 1, "criterion_2": 4, "criterion_3": 3, "not on the page": 3])
        XCTAssertEqual(uploads.bodies.last?["criterion_2"]?.comments, "note 2")
    }

    func test_note_whenTheServerHasPointsThatThePhoneDoesNotKnow_shouldGoOutWithThem() {
        loseAnswerAndRead()

        // WHEN
        let uploads = openPageAgain(server: ["criterion_2": .init(points: 4, rating_id: "r4")])
        interactor.updateComment(criterionId: "criterion_2", comment: "some note")
        drainMainQueue()

        // THEN
        XCTAssertEqual(uploads.bodies.last, ["criterion_2": .init(comments: "some note", points: 4, rating_id: "r4")])
    }

    func test_choice_whenAnotherAccountWorkedInTheBackgroundAfterAnError_shouldStillWaitForTheServer() {
        loseAnswerAndRead()
        let session = environment.currentSession
        environment.currentSession = .make(userID: "some other id")
        environment.currentSession = session

        // WHEN
        let uploads = openPageAgain(server: ["criterion_2": .init(points: 4)])
        choose(1)
        drainMainQueue()

        // THEN
        XCTAssertEqual(uploads.bodies.last?.mapValues(\.points), ["criterion_1": 1, "criterion_2": 4])
    }

    func test_zeroPoints_shouldStayAChoiceThroughAReadAndASave() throws {
        let zero: APIRubricAssessmentMap = ["criterion_2": .init(comments: "some note", points: 0, rating_id: "r0")]
        submission = Submission.make(from: makeAnswer(attempt: 7, matrix: zero), in: databaseClient)
        interactor = RubricGradingInteractorLive(assignment: assignment, submission: submission, env: environment)
        let step = try makeStep("r0")
        XCTAssertEqual(step.isSelected, true)

        // WHEN
        readAfterAnError(server: zero)
        // THEN
        XCTAssertEqual(step.isSelected, true)

        // WHEN
        let uploads = mockUploads()
        uploads.resume()
        choose(1)
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.last?["criterion_2"], zero["criterion_2"])
    }

    func test_note_whenTheMatrixHidesItsPoints_shouldNotBeAChoice() throws {
        assignment.hideRubricPoints = true
        let hidden: APIRubricAssessmentMap = [
            "criterion_1": .init(points: 1, rating_id: "r1"),
            "criterion_2": .init(comments: "only a note", rating_id: "r0")
        ]
        submission = Submission.make(from: makeAnswer(attempt: 7, matrix: hidden), in: databaseClient)
        interactor = RubricGradingInteractorLive(assignment: assignment, submission: submission, env: environment)
        let step = try makeStep("r0")
        XCTAssertEqual(step.isSelected, false)

        // WHEN
        readAfterAnError(server: hidden)
        let uploads = mockUploads()
        uploads.resume()
        interactor.selectRating(criterionId: "criterion_3", points: 3, ratingId: "r3")
        drainMainQueue()

        // THEN
        XCTAssertEqual(step.isSelected, false)
        XCTAssertEqual(uploads.bodies.last, [
            "criterion_1": .init(points: 1, rating_id: "r1"),
            "criterion_2": .init(comments: "only a note"),
            "criterion_3": .init(points: 3, rating_id: "r3")
        ])
    }

    func test_choice_whenOnlyAStepWithPointsIsNamed_shouldStay() {
        submission = Submission.make(from: makeAnswer(attempt: 7, matrix: ["criterion_2": .init(rating_id: "r4")]), in: databaseClient)
        interactor = RubricGradingInteractorLive(assignment: assignment, submission: submission, env: environment)
        let uploads = mockUploads()
        uploads.resume()

        choose(1)
        drainMainQueue()

        XCTAssertEqual(uploads.bodies.last?["criterion_2"], APIRubricAssessment(rating_id: "r4"))
    }

    func test_criterionOutsideTheSum_shouldKeepItsPointsAndNotCount() {
        let matrix: APIRubricAssessmentMap = ["criterion_3": .init(comments: "some note", points: 7, rating_id: "r7")]
        submission = Submission.make(from: makeAnswer(attempt: 7, matrix: matrix), in: databaseClient)
        interactor = RubricGradingInteractorLive(assignment: assignment, submission: submission, env: environment)
        readAfterAnError(server: matrix)
        let uploads = mockUploads()
        uploads.resume()

        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")
        drainMainQueue()

        XCTAssertEqual(interactor.totalRubricScore.value, 4)
        XCTAssertEqual(uploads.bodies.last?["criterion_3"], matrix["criterion_3"])
    }

    func test_choice_whenTheServerAnswersWithoutAMatrix_shouldGoOutAlone() {
        loseAnswerAndRead()

        // WHEN
        let uploads = openPageAgain(server: nil)
        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")
        drainMainQueue()

        // THEN
        XCTAssertEqual(uploads.bodies.last, ["criterion_2": .init(points: 4, rating_id: "r4")])
    }

    func test_choices_whenTheMatrixWasRemovedOnTheWeb_shouldKeepOnlyWhatIsNotSaved() {
        // WHEN
        interactor.page = self
        mockServer(nil)
        mockUploads(error: NSError.internalError()).resume()
        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")
        drainMainQueue()

        // THEN
        XCTAssertEqual(interactor.totalRubricScore.value, 4)
        XCTAssertEqual(RubricAssessment.matrix(submissionID: submission.id, in: databaseClient), [:])
    }

    // MARK: - Read in the background

    func test_readInBackground_shouldShowWhatTheServerHasAndSendNothing() {
        let uploads = mockUploads()
        uploads.resume()

        // WHEN someone has changed it on the web
        mockServer(["criterion_2": .init(comments: "newer note", points: 4)])
        interactor.readInBackground()
        drainMainQueue()
        // THEN
        XCTAssertEqual(interactor.totalRubricScore.value, 4)
        XCTAssertEqual(interactor.savedNote(criterionId: "criterion_2"), "newer note")

        // WHEN someone has removed it
        mockServer(nil)
        interactor.readInBackground()
        drainMainQueue()
        // THEN
        XCTAssertEqual(interactor.totalRubricScore.value, 0)
        XCTAssertEqual(uploads.bodies.count, 0)
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)
    }

    func test_choice_duringAReadInBackground_shouldWaitForIt() {
        let uploads = mockUploads()
        uploads.resume()
        let server = mockServer(["criterion_1": .init(points: 7), "criterion_2": .init(points: 4)])
        server.suspend()
        interactor.readInBackground()

        // WHEN
        choose(1)
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.count, 0)
        XCTAssertEqual(interactor.isSaving.value, true)
        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)

        // WHEN
        server.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.count, 1)
        XCTAssertEqual(uploads.bodies.last?.mapValues(\.points), ["criterion_1": 1, "criterion_2": 4])
        XCTAssertEqual(interactor.isSaving.value, false)
    }

    func test_choice_whenTheReadInBackgroundFails_shouldWaitForAGoodRead() {
        let uploads = mockUploads()
        uploads.resume()
        var errorCount = 0
        interactor.page = self
        interactor.showSaveError.sink { _ in errorCount += 1 }.store(in: &cancellables)
        let server = mockServer(nil, error: NSError.internalError())
        server.suspend()
        interactor.readInBackground()

        // WHEN
        choose(1)
        server.resume()
        drainMainQueue()
        // THEN the matrix on the phone can be old
        XCTAssertEqual(uploads.bodies.count, 0)
        XCTAssertEqual(errorCount, 1)
        XCTAssertEqual(interactor.isSaving.value, false)

        // WHEN
        mockServer(["criterion_2": .init(points: 4)])
        choose(1)
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploads.bodies.last?.mapValues(\.points), ["criterion_1": 1, "criterion_2": 4])
        XCTAssertEqual(errorCount, 1)
    }

    func test_readInBackground_whenItFailsAndNothingWaits_shouldSayNothing() {
        var errorCount = 0
        interactor.page = self
        interactor.showSaveError.sink { _ in errorCount += 1 }.store(in: &cancellables)
        mockServer(nil, error: NSError.internalError())

        interactor.readInBackground()
        drainMainQueue()

        XCTAssertEqual(errorCount, 0)
        XCTAssertEqual(interactor.totalRubricScore.value, 5)
    }

    func test_choice_duringAReadInBackground_whenThePersonChanges_shouldNotGoOut() {
        let uploads = mockUploads()
        uploads.resume()
        let server = mockServer(["criterion_1": .init(points: 7)])
        server.suspend()
        interactor.readInBackground()
        choose(1)

        environment.currentSession = .make(userID: "some other id")
        server.resume()
        drainMainQueue()

        XCTAssertEqual(uploads.bodies.count, 0)
        XCTAssertEqual(interactor.isSaving.value, false)
    }

    // MARK: - One line with the results

    func test_choice_whileAResultIsOnItsWay_shouldWaitForItsAnswer() {
        let answer = PassthroughSubject<Void, Error>()
        interactor.line = GradeSender(save: { _ in answer.eraseToAnyPublisher() }, sayOnOtherPage: { _ in })
        let uploads = mockUploads()
        uploads.resume()
        interactor.line?.send(.init(excused: nil, grade: "5"))

        choose(1)
        drainMainQueue()
        XCTAssertEqual(uploads.bodies.count, 0)
        XCTAssertEqual(interactor.isSaving.value, true)

        answer.send(completion: .finished)
        drainMainQueue()
        XCTAssertEqual(uploads.bodies.count, 1)
        XCTAssertEqual(interactor.isSaving.value, false)
        XCTAssertEqual(interactor.line?.hasUnsentWork, false)
    }

    func test_result_thatIsTypedAfterTwoChoices_shouldGoOutAfterBoth() {
        let uploads = mockUploads()
        var choicesBefore: [Int] = []
        interactor.line = GradeSender(
            save: { _ in
                choicesBefore.append(uploads.bodies.count)
                return Just(()).setFailureType(to: Error.self).eraseToAnyPublisher()
            },
            sayOnOtherPage: { _ in }
        )
        choose(1)
        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")

        // WHEN the second choice still waits
        interactor.line?.send(.init(excused: nil, grade: "7"))
        uploads.resume()
        drainMainQueue()

        // THEN
        XCTAssertEqual(uploads.bodies.count, 2)
        XCTAssertEqual(choicesBefore, [2])
    }

    func test_result_whenTheServerCannotBeReadForAChoice_shouldStillGoOut() {
        interactor.page = self
        mockServer(nil, error: NSError.internalError())
        mockUploads(error: NSError.internalError()).resume()
        choose(1)
        drainMainQueue()
        var sentCount = 0
        interactor.line = GradeSender(
            save: { _ in
                sentCount += 1
                return Just(()).setFailureType(to: Error.self).eraseToAnyPublisher()
            },
            sayOnOtherPage: { _ in }
        )

        // WHEN the choice needs a read first, and that fails
        choose(1)
        interactor.line?.send(.init(excused: nil, grade: "7"))
        drainMainQueue()

        // THEN
        XCTAssertEqual(sentCount, 1)
        XCTAssertEqual(interactor.isSaving.value, false)
    }

    func test_turn_whenThePersonChangesDuringTheRead_shouldLetTheLineGo() {
        let line = GradeSender(
            place: .init(env: environment, name: "some name"),
            save: { _ in Just(()).setFailureType(to: Error.self).eraseToAnyPublisher() },
            sayOnOtherPage: { _ in }
        )
        loseAnswerAndRead()
        let server = mockServer(["criterion_2": .init(points: 4)])
        server.suspend()
        let uploads = mockUploads()
        uploads.resume()
        interactor.line = line
        choose(1)
        XCTAssertEqual(line.hasUnsentWork, true)

        environment.currentSession = .make(userID: "some other id")
        server.resume()
        drainMainQueue()

        XCTAssertEqual(uploads.bodies.count, 0)
        XCTAssertEqual(line.hasUnsentWork, false)
        XCTAssertEqual(interactor.isSaving.value, false)
    }

    func test_turn_whenThePageClosesDuringTheRead_shouldGoOutAndLetTheLineGo() {
        let line = GradeSender(
            place: .init(env: environment, name: "some name"),
            save: { _ in Just(()).setFailureType(to: Error.self).eraseToAnyPublisher() },
            sayOnOtherPage: { _ in }
        )
        loseAnswerAndRead()
        let server = mockServer(["criterion_2": .init(points: 4)])
        server.suspend()
        let uploads = mockUploads()
        uploads.resume()
        interactor.line = line
        choose(1)

        interactor = nil
        server.resume()
        drainMainQueue()

        XCTAssertEqual(uploads.bodies.map { $0.mapValues(\.points) }, [["criterion_1": 1, "criterion_2": 4]])
        XCTAssertEqual(line.hasUnsentWork, false)
        XCTAssertEqual(environment.keptForPerson.isEmpty, true)
    }

    func test_choice_whenThePersonChangesWhileItWaitsForAResult_shouldNotGoOut() {
        let answer = PassthroughSubject<Void, Error>()
        interactor.line = GradeSender(
            place: .init(env: environment, name: "some name"),
            save: { _ in answer.eraseToAnyPublisher() },
            sayOnOtherPage: { _ in }
        )
        let uploads = mockUploads()
        uploads.resume()
        interactor.line?.send(.init(excused: nil, grade: "5"))
        choose(1)

        environment.currentSession = .make(userID: "some other id")
        answer.send(completion: .finished)
        drainMainQueue()

        XCTAssertEqual(uploads.bodies.count, 0)
        XCTAssertEqual(interactor.isSaving.value, false)
    }

    // MARK: - A note does not change the result

    func test_note_whenTheResultWasTyped_shouldSendTheResultAgainAfterTheMatrix() {
        let server = useServer(.init(grade: "7", score: 7))

        // WHEN
        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 30)
        // THEN
        XCTAssertEqual(server.log, ["read", "matrix", "result 7.0"])
        XCTAssertEqual(server.result.score, 7)
        XCTAssertEqual(server.matrix["criterion_1"]?.comments, "new note")
        XCTAssertEqual(interactor.isSaving.value, false)
        XCTAssertEqual(interactor.line?.hasUnsentWork, false)
    }

    func test_note_whenTheResultIsTheSum_shouldSendOnlyTheMatrix() {
        let server = useServer(.init(grade: "5", score: 5))

        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 30)

        XCTAssertEqual(server.log, ["read", "matrix"])
    }

    func test_choice_whenTheResultWasTyped_shouldLetTheMatrixSetIt() {
        let server = useServer(.init(grade: "7", score: 7))

        // WHEN a step is chosen, together with a note
        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")
        interactor.updateComment(criterionId: "criterion_2", comment: "some note")
        drainMainQueue(thoroughness: 30)

        // THEN
        XCTAssertEqual(server.log.contains { $0.hasPrefix("result") }, false)
        XCTAssertEqual(server.result.score, 9)
    }

    func test_choice_whenTheServerHasItSinceALostAnswer_shouldStillSetTheResult() {
        interactor.page = self
        let server = useServer(.init())
        server.losesAnswerOfMatrix = true
        server.failsForReads = true
        let tapStep = { [self] in interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4") }

        // WHEN the server has the step, and the teacher reads that it was not saved
        tapStep()
        drainMainQueue(thoroughness: 40)
        interactor.didReadError()
        // THEN
        XCTAssertEqual(server.result.score, 9)
        XCTAssertEqual(interactor.totalRubricScore.value, 5)

        // WHEN
        server.losesAnswerOfMatrix = false
        server.failsForReads = false
        interactor.line?.send(.init(excused: nil, grade: "7"))
        drainMainQueue(thoroughness: 40)
        XCTAssertEqual(server.result.score, 7)
        tapStep()
        drainMainQueue(thoroughness: 40)
        // THEN the newer choice wins
        XCTAssertEqual(server.result.score, 9)
        XCTAssertEqual(server.log.last, "matrix")
        XCTAssertEqual(interactor.line?.hasUnsentWork, false)
    }

    func test_choice_whenItIsRefusedAfterARefusedResult_shouldOfferTheResultAgain() {
        interactor.page = self
        let server = useServer(.init())
        server.failsForResults = true
        interactor.line?.send(.init(excused: nil, grade: "7"))
        drainMainQueue(thoroughness: 40)
        XCTAssertEqual(interactor.line?.state.value, .failure)

        // WHEN
        server.refusedMatrixCount = 1
        interactor.line?.forgetGrade()
        XCTAssertEqual(interactor.line?.state.value, .idle)
        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")
        drainMainQueue(thoroughness: 40)
        // THEN
        XCTAssertEqual(interactor.line?.state.value, .failure)
        XCTAssertEqual(interactor.line?.unsavedGrade, .init(excused: nil, grade: "7"))
    }

    func test_choice_whenOnlyItsAnswerIsLostAfterARefusedResult_shouldTakeTheOfferAway() {
        interactor.page = self
        let server = useServer(.init())
        server.failsForResults = true
        interactor.line?.send(.init(excused: nil, grade: "7"))
        drainMainQueue(thoroughness: 40)

        // WHEN the server has the step
        server.losesAnswerOfMatrix = true
        interactor.line?.forgetGrade()
        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")
        drainMainQueue(thoroughness: 40)
        // THEN
        XCTAssertEqual(server.result.score, 9)
        XCTAssertEqual(interactor.line?.state.value, .idle)
        XCTAssertEqual(interactor.line?.unsavedGrade, nil)
    }

    func test_step_whenItChangesNothing_shouldStillCountAsAChoice() {
        let server = useServer(.init(grade: "7", score: 7))

        interactor.selectRating(criterionId: "criterion_1", points: 5, ratingId: "")
        drainMainQueue(thoroughness: 40)

        XCTAssertEqual(server.log, ["matrix"])
        XCTAssertEqual(server.result.score, 5)
    }

    /// The points are taken away, that is refused, and a note takes it along. The matrix of the server has no points either.
    func test_note_whenARefusedChoiceLeavesNoTraceInTheMatrix_shouldStillLetItSetTheResult() {
        interactor.page = self
        let server = useServer(.init(grade: "7", score: 7))
        server.matrix = [:]
        interactor.readInBackground()
        drainMainQueue(thoroughness: 40)
        server.refusedMatrixCount = 1
        server.saves?.suspend()

        interactor.clearRating(criterionId: "criterion_1")
        interactor.updateComment(criterionId: "criterion_2", comment: "new note")
        server.saves?.resume()
        drainMainQueue(thoroughness: 60)

        XCTAssertEqual(server.log.suffix(1), ["matrix"])
        XCTAssertEqual(server.result.score, 0)
        XCTAssertEqual(interactor.line?.hasUnsentWork, false)
    }

    /// The teacher takes the step back while the phone reads the server again.
    func test_note_whenARefusedStepWasTakenBack_shouldNotChangeTheResult() {
        interactor.page = self
        let server = useServer(.init(grade: "7", score: 7))
        server.refusedMatrixCount = 1
        server.suspendReads()

        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")
        drainMainQueue(thoroughness: 30)
        XCTAssertEqual(server.log, ["refused matrix"])
        interactor.didReadError()
        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        server.resumeReads()
        drainMainQueue(thoroughness: 60)

        XCTAssertEqual(server.matrix["criterion_2"]?.points, nil)
        XCTAssertEqual(server.matrix["criterion_1"]?.comments, "new note")
        XCTAssertEqual(server.result.score, 7)
        XCTAssertEqual(interactor.line?.hasUnsentWork, false)
    }

    /// The page is then as it was before the step, but the server is not.
    func test_choice_whenItIsTakenAwayAndTheAnswerToTheStepIsLost_shouldNotComeBack() {
        interactor.page = self
        let server = useServer(.init())
        server.losesAnswerOfMatrix = true
        server.saves?.suspend()

        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")
        interactor.clearRating(criterionId: "criterion_2")
        server.saves?.resume()
        drainMainQueue(thoroughness: 60)

        XCTAssertEqual(server.log.filter { $0 == "matrix" }.count, 2)
        XCTAssertEqual(server.matrix["criterion_2"]?.points, nil)
    }

    /// The matrix of the server is then the same as the refused one, but that does not show that it arrived.
    func test_choice_whenItChangesNothingAndIsRefused_shouldOfferTheResultAgain() {
        interactor.page = self
        let server = useServer(.init(grade: "5", score: 5))
        server.failsForResults = true
        interactor.line?.send(.init(excused: nil, grade: "7"))
        drainMainQueue(thoroughness: 30)
        server.refusedMatrixCount = 1

        interactor.line?.forgetGrade()
        interactor.clearRating(criterionId: "criterion_2")
        drainMainQueue(thoroughness: 60)

        XCTAssertEqual(server.log.contains("refused matrix"), true)
        XCTAssertEqual(interactor.line?.unsavedGrade?.grade, "7")
        XCTAssertEqual(interactor.line?.state.value, .failure)
    }

    /// A step, then a result, then a note. The step is refused, and the note takes it along.
    func test_note_whenARefusedStepIsOlderThanTheResult_shouldKeepTheResult() {
        interactor.page = self
        let server = useServer(.init())
        server.refusedMatrixCount = 1

        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")
        interactor.line?.send(.init(excused: nil, grade: "7"))
        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 60)

        XCTAssertEqual(server.matrix["criterion_2"]?.points, 4)
        XCTAssertEqual(server.matrix["criterion_1"]?.comments, "new note")
        XCTAssertEqual(server.result.score, 7)
        XCTAssertEqual(interactor.line?.hasUnsentWork, false)
    }

    func test_note_whenTheStudentIsExcusedOrHasNoResult_shouldKeepThat() {
        // WHEN
        var server = useServer(.init(isExcused: true))
        interactor.updateComment(criterionId: "criterion_1", comment: "note 1")
        drainMainQueue(thoroughness: 30)
        // THEN
        XCTAssertEqual(server.log, ["read", "matrix", "excused"])

        // WHEN
        server = useServer(.init())
        interactor.updateComment(criterionId: "criterion_1", comment: "note 2")
        drainMainQueue(thoroughness: 30)
        // THEN
        XCTAssertEqual(server.log, ["read", "matrix", "result "])
    }

    func test_note_whileAResultIsOnItsWay_shouldKeepTheNewResult() {
        let server = useServer(.init(grade: "5", score: 5))

        interactor.line?.send(.init(excused: nil, grade: "8"))
        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 30)

        XCTAssertEqual(server.log, ["result 8", "read", "matrix", "result 8.0"])
    }

    func test_result_thatIsTypedAfterANote_shouldWin() {
        let server = useServer(.init(grade: "7", score: 7))

        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        interactor.line?.send(.init(excused: nil, grade: "8"))
        drainMainQueue(thoroughness: 40)

        XCTAssertEqual(server.log.last, "result 8")
        XCTAssertEqual(server.result.score, 8)
    }

    func test_note_whenTheResultCannotBeSentAgain_shouldSetTheMark() {
        let server = useServer(.init(grade: "7", score: 7))
        server.failsForResults = true

        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 30)

        XCTAssertEqual(interactor.line?.state.value, .failure)
        XCTAssertEqual(interactor.line?.unsavedGrade, .init(excused: nil, grade: "7.0"))
    }

    func test_note_whenTheResultCannotBeSentAgain_shouldSayItInTheDrawerUntilItIsSaved() {
        let server = useServer(.init(grade: "7", score: 7))
        server.failsForResults = true
        let page = SpeedGraderSubmissionGradesViewModel(
            assignment: assignment,
            submission: submission,
            gradeInteractor: GradeInteractorMock(),
            sender: interactor.line
        )

        // WHEN
        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 30)
        // THEN the server has the sum, the line names the other one, and the field does not show it as if it was saved
        XCTAssertEqual(server.result.score, 5)
        XCTAssertEqual(page.gradeNotSavedMessage, "“\(String.format(pts: 7))” could not be saved.")
        XCTAssertEqual(page.unsavedText(inputType: .points), nil)

        // WHEN
        server.failsForResults = false
        page.gradeSavingRetryTapped()
        drainMainQueue(thoroughness: 30)
        // THEN
        XCTAssertEqual(server.result.score, 7)
        XCTAssertEqual(page.gradeNotSavedMessage, nil)
    }

    func test_note_whenOnlyTheAnswerIsLost_shouldStillKeepTheResult() {
        interactor.page = self
        let server = useServer(.init(grade: "7", score: 7))
        server.losesAnswerOfMatrix = true

        // WHEN
        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 40)
        // THEN
        XCTAssertEqual(server.log.prefix(4), ["read", "matrix", "read", "result 7.0"])
        XCTAssertEqual(server.result.score, 7)

        // WHEN it goes out again, without any change
        server.losesAnswerOfMatrix = false
        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 40)
        // THEN
        XCTAssertEqual(server.result.score, 7)
    }

    func test_choice_afterANoteAndExcused_shouldWin() {
        let server = useServer(.init(grade: "7", score: 7))
        server.suspendReads()

        // WHEN the note still waits for its read
        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        excuse()
        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")
        server.resumeReads()
        drainMainQueue(thoroughness: 50)

        // THEN
        XCTAssertEqual(server.result.isExcused, false)
        XCTAssertEqual(server.result.score, 9)
        XCTAssertEqual(server.log, ["read", "matrix", "excused", "matrix"])
    }

    func test_choice_afterANoteThatWaitsForTheMatrixOfTheServer_shouldGoOutAfterExcused() {
        let server = useServer(.init(grade: "7", score: 7))
        server.suspendReads()
        interactor.readInBackground()

        // WHEN the note has a place in the line, but has not used it
        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        excuse()
        interactor.selectRating(criterionId: "criterion_2", points: 4, ratingId: "r4")
        server.resumeReads()
        drainMainQueue(thoroughness: 50)

        // THEN
        XCTAssertEqual(server.result.isExcused, false)
        XCTAssertEqual(server.result.score, 9)
    }

    func test_note_whenAnotherTeacherHasSentAMatrixAfterAnError_shouldLeaveTheirResult() {
        interactor.page = self
        let server = useServer(.init(grade: "7", score: 7))
        server.losesAnswerOfMatrix = true
        server.didGetMatrix = {
            server.matrix = ["criterion_1": .init(points: 2)]
            server.result = .init(grade: "2", score: 2)
        }

        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 40)

        XCTAssertEqual(server.log.contains { $0.hasPrefix("result") }, false)
        XCTAssertEqual(server.result.score, 2)
        // The mark offers the old one.
        XCTAssertEqual(interactor.line?.state.value, .failure)
        XCTAssertEqual(interactor.line?.unsavedGrade, .init(excused: nil, grade: "7.0"))
    }

    func test_note_whenTheResultCannotBeRead_shouldNotSendTheMatrix() {
        interactor.page = self
        var errorCount = 0
        interactor.showSaveError.sink { _ in errorCount += 1 }.store(in: &cancellables)
        let server = useServer(.init(grade: "7", score: 7))
        server.failsForReads = true

        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 30)

        XCTAssertEqual(server.log.contains("matrix"), false)
        XCTAssertEqual(errorCount, 1)
        XCTAssertEqual(interactor.isSaving.value, false)
        XCTAssertEqual(interactor.line?.hasUnsentWork, false)
    }

    func test_note_whenThePersonChangesAfterTheMatrix_shouldNotSendTheResult() {
        let server = useServer(.init(grade: "7", score: 7))
        server.didGetMatrix = { [environment] in environment?.currentSession = .make(userID: "some other id") }

        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 30)

        XCTAssertEqual(server.log, ["read", "matrix"])
        XCTAssertEqual(interactor.line?.state.value, .failure)
    }

    func test_note_whenTheMatrixDoesNotSetTheResult_shouldOnlySendTheMatrix() {
        let server = useServer(.init(grade: "7", score: 7))
        interactor.line = nil

        interactor.updateComment(criterionId: "criterion_1", comment: "new note")
        drainMainQueue(thoroughness: 30)

        XCTAssertEqual(server.log, ["matrix"])
    }

    // MARK: - Private helpers

    /// Does as the real one: each matrix sets the result to its sum.
    private final class Server {
        struct Result {
            var isExcused = false
            var grade: String?
            var score: Double?
        }

        var matrix: APIRubricAssessmentMap = ["criterion_1": .init(comments: "comment", points: 5)]
        var result: Result
        var log: [String] = []
        var failsForReads = false
        var failsForResults = false
        var losesAnswerOfMatrix = false
        var refusedMatrixCount = 0
        var didGetMatrix: () -> Void = {}
        var reads: APIMock?
        var saves: APIMock?

        func suspendReads() { reads?.suspend() }
        func resumeReads() { reads?.resume() }

        init(_ result: Result) {
            self.result = result
        }

        /// - returns: False if the app must see an error.
        func take(_ body: PutSubmissionGradeRequest.Body?) -> Bool {
            if let matrix = body?.rubric_assessment {
                if refusedMatrixCount > 0 {
                    refusedMatrixCount -= 1
                    log.append("refused matrix")
                    return false
                }
                log.append("matrix")
                self.matrix = matrix
                let sum = matrix.values.compactMap(\.points).reduce(0, +)
                result = .init(grade: String(Int(sum)), score: sum)
                didGetMatrix()
                return !losesAnswerOfMatrix
            }
            if body?.submission?.excuse == true {
                log.append("excused")
                if !failsForResults { result = .init(isExcused: true) }
            } else {
                let grade = body?.submission?.posted_grade ?? ""
                log.append("result \(grade)")
                if !failsForResults { result = .init(grade: grade, score: Double(grade)) }
            }
            return !failsForResults
        }
    }

    /// As the menu of the status does it.
    private func excuse() {
        _ = interactor.line?.run(saysError: true) { [testData, environment] in
            GradeSubmission(courseID: testData.courseId, assignmentID: testData.assignmentId, userID: testData.userId, excused: true)
                .fetchWithFuture(environment: environment!)
                .mapToVoid()
                .eraseToAnyPublisher()
        }
    }

    private func useServer(_ result: Server.Result) -> Server {
        let server = Server(result)
        // The phone knows the attempt of the answers. Else each answer would start a read.
        submission.assignmentID = testData.assignmentId
        submission.attempt = 0
        let makeAnswer = { [testData] in
            APISubmission.make(
                assignment_id: testData.assignmentId,
                attempt: 0,
                entered_grade: server.result.grade,
                entered_score: server.result.score,
                excused: server.result.isExcused,
                id: testData.submissionId,
                rubric_assessment: server.matrix,
                user_id: testData.userId
            )
        }
        let read = GetSubmission(context: .course(testData.courseId), assignmentID: testData.assignmentId, userID: testData.userId)
        server.reads = api.mock(read.request) { _ in
            server.log.append("read")
            return server.failsForReads ? (nil, nil, NSError.internalError()) : (makeAnswer(), nil, nil)
        }
        let save = GradeSubmission(courseID: testData.courseId, assignmentID: testData.assignmentId, userID: testData.userId)
        server.saves = api.mock(withData: save.request) { request in
            let isSaved = server.take(request.httpBody.flatMap { try? APIJSONDecoder().decode(PutSubmissionGradeRequest.Body.self, from: $0) })
            return isSaved ? (try? APIJSONEncoder().encode(makeAnswer()), nil, nil) : (nil, nil, NSError.internalError())
        }
        interactor.line = GradeSender(
            save: { [testData, environment] in
                GradeSubmission(
                    courseID: testData.courseId,
                    assignmentID: testData.assignmentId,
                    userID: testData.userId,
                    excused: $0.excused,
                    grade: $0.grade
                )
                .fetchWithFuture(environment: environment!)
                .mapToVoid()
                .eraseToAnyPublisher()
            },
            sayOnOtherPage: { _ in }
        )
        return server
    }

    private func makeAnswer(attempt: Int, matrix: APIRubricAssessmentMap? = nil) -> APISubmission {
        .make(
            assignment_id: testData.assignmentId,
            attempt: attempt,
            id: testData.submissionId,
            rubric_assessment: matrix,
            user_id: testData.userId
        )
    }

    private func makeStep(_ id: String) throws -> RubricRatingViewModel {
        let criterion = try XCTUnwrap(assignment.rubric?.first { $0.id == "criterion_2" })
        let ratings = try XCTUnwrap(criterion.ratings)
        let rating = try XCTUnwrap(ratings.first { $0.id == id })
        return RubricRatingViewModel(rating: rating, stepIDs: Set(ratings.map(\.id)), criterionId: criterion.id, interactor: interactor)
    }

    /// The page stays open, so it keeps the choice.
    private func readAfterAnError(server: APIRubricAssessmentMap) {
        interactor.page = self
        mockServer(server)
        mockUploads(error: NSError.internalError()).resume()
        interactor.updateComment(criterionId: "criterion_2", comment: interactor.savedNote(criterionId: "criterion_2"))
        drainMainQueue()
    }

    /// The page closes after a choice whose answer is lost, and the read after it fails too.
    private func loseAnswerAndRead() {
        interactor.showOnOtherPage = { _ in }
        mockServer(nil, error: NSError.internalError())
        mockUploads(error: NSError.internalError()).resume()
        choose(1)
        drainMainQueue()
    }

    private func openPageAgain(server: APIRubricAssessmentMap?) -> Uploads {
        mockServer(server)
        let uploads = mockUploads()
        uploads.resume()
        interactor = .sender(assignment: assignment, submission: submission, env: environment)
        return uploads
    }

    @discardableResult
    private func mockServer(_ matrix: APIRubricAssessmentMap?, attempt: Int? = nil, error: Error? = nil) -> APIMock {
        let useCase = GetSubmission(context: .course(assignment.courseID), assignmentID: assignment.id, userID: submission.userID)
        let answer = makeAnswer(attempt: attempt ?? submission.attempt, matrix: matrix)
        return api.mock(useCase, value: error == nil ? answer : nil, error: error)
    }

    private final class Uploads {
        var bodies: [APIRubricAssessmentMap] = []
        var mock: APIMock?

        func suspend() { mock?.suspend() }
        func resume() { mock?.resume() }
    }

    /// They wait for `resume()`.
    private func mockUploads(answer: APISubmission? = nil, error: Error? = nil) -> Uploads {
        let uploads = Uploads()
        let request = GradeSubmission(courseID: assignment.courseID, assignmentID: assignment.id, userID: submission.userID).request
        uploads.mock = api.mock(withData: request) { request in
            let body = request.httpBody.flatMap { try? APIJSONDecoder().decode(PutSubmissionGradeRequest.Body.self, from: $0) }
            uploads.bodies.append(body?.rubric_assessment ?? [:])
            return (answer.flatMap { try? APIJSONEncoder().encode($0) }, nil, error)
        }
        uploads.suspend()
        return uploads
    }

    private func choose(_ count: Int) {
        for number in 1...count {
            interactor.selectRating(criterionId: "criterion_\(number)", points: 1, ratingId: "r\(number)")
        }
    }
}
