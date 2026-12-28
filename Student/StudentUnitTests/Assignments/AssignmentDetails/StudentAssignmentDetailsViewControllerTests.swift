//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import Foundation
@testable import Student
import XCTest
@testable import TestsFoundation
@testable import Core

class StudentAssignmentDetailsViewControllerTests: StudentTestCase {
    var courseID = "1"
    var assignmentID = "1"
    var viewController: StudentAssignmentDetailsViewController!
    var prevSpeed: Float = 1
    private var dateTextsProvider: AssignmentDateTextsProviderMock!

    override func setUp() {
        super.setUp()
        dateTextsProvider = .init()
        viewController = StudentAssignmentDetailsViewController.create(
            courseID: courseID,
            assignmentID: assignmentID,
            dateTextsProvider: dateTextsProvider,
            env: env
        )
        prevSpeed = AppEnvironment.shared.window?.layer.speed ?? 1
        AppEnvironment.shared.window?.layer.speed = 100
    }

    override func tearDown() {
        viewController = nil
        dateTextsProvider = nil
        AppEnvironment.shared.window?.layer.speed = prevSpeed
        super.tearDown()
    }

    func load() {
        XCTAssertNotNil(viewController.view)
    }

    func testViewDidLoad() {
        load()

        XCTAssertEqual(viewController.lockedSubheaderWebView.superview, viewController.lockedSubheaderPlace)
        XCTAssertEqual(viewController.lockedSubheaderWebView.configuration.websiteDataStore, WebStore.current)
        XCTAssertEqual(viewController.titleSubtitleView.title, "Assignment Details")
        XCTAssertEqual(viewController.submitAssignmentButton.alpha, 1.0)
        XCTAssertEqual(viewController.scrollView?.contentInset, .zero)
        XCTAssertEqual(viewController.scrollView?.verticalScrollIndicatorInsets, .zero)
        XCTAssertEqual(viewController.submissionTypesSection?.header.text, "Submission Types")
        XCTAssertEqual(viewController.fileTypesSection?.header.text, "File Types")
        // The storyboard has no word for it, so this one comes from the texts that are translated.
        XCTAssertEqual(viewController.lockedSectionHeader.text, "Locked")
        XCTAssertEqual(viewController.attemptsHeadingLabel.text, "Attempts")
        XCTAssertEqual(viewController.gradeHeadingLabel?.text, "Grade")
        XCTAssertEqual(viewController.descriptionHeadingLabel?.text, "Description")
        XCTAssertEqual(viewController.quizAttemptsLabel?.text, "Allowed Attempts:")
        XCTAssertEqual(viewController.quizHeadingLabel?.text, "Settings")
        XCTAssertEqual(viewController.quizQuestionsLabel?.text, "Questions:")
        XCTAssertEqual(viewController.quizTimeLimitLabel?.text, "Time Limit:")
        XCTAssertEqual(viewController.submittedLabel?.text, "Successfully submitted!")
        XCTAssertEqual(viewController.submittedDetailsLabel?.text, "Your submission is now waiting to be graded.")
        XCTAssertEqual(viewController.submissionButton?.title(for: .normal), "Submission & Feedback")
        XCTAssertNotNil(viewController.lockedIconImageView.image)
    }

    func testUpdateNavBar() {
        load()

        _ = UINavigationController(rootViewController: viewController)

        viewController.updateNavBar(subtitle: "hello", backgroundColor: .red)
        XCTAssertEqual(viewController.titleSubtitleView.subtitle, "hello")

        if #unavailable(iOS 26) {
            XCTAssertEqual(viewController.navigationController?.navigationBar.barTintColor?.hexString, UIColor.red.hexString)
        }
    }

    func testShowSubmitAssignmentButton() {
        load()

        viewController.showSubmitAssignmentButton(title: "hello")
        XCTAssertEqual(viewController.submitAssignmentButton.title(for: .normal), "hello")
        XCTAssertEqual(viewController.submitAssignmentButton.alpha, 1.0)
        XCTAssertNotEqual(viewController.scrollViewBottom.constant, 0)

        viewController.showSubmitAssignmentButton(title: nil)
        XCTAssertEqual(viewController.scrollView?.contentInset, .zero)
        XCTAssertEqual(viewController.scrollView?.verticalScrollIndicatorInsets, .zero)
        XCTAssertEqual(viewController.submitAssignmentButton.alpha, 0)
    }

    func testHideDescription() {
        mockCourse()
        let a = APIAssignment.make( locked_for_user: true, unlock_at: Date().addDays(1) )
        api.mock(viewController.presenter!.assignments, value: a)

        load()

        XCTAssertEqual(viewController.descriptionHeader?.isHidden, true)
    }

    func testShowDescription() {
        mockCourse()
        let a = APIAssignment.make()
        api.mock(viewController.presenter!.assignments, value: a)

        load()

        XCTAssertEqual(viewController.descriptionView?.isHidden, false)
        XCTAssertEqual(viewController.descriptionHeadingLabel?.isHidden, false)
    }

    func testGradeCellNotHidden() {
        load()
        XCTAssertEqual(viewController.gradeSection?.isHidden, false)
    }

    func testHideGradeCell() {
        mockCourse()
        let a = APIAssignment.make(submission: nil)
        api.mock(viewController.presenter!.assignments, value: a)

        load()

        XCTAssertEqual(viewController.gradeSection?.isHidden, true)
        XCTAssertEqual(viewController.gradeStatisticGraphView?.isHidden, true)
    }

    func testUpdateQuizSettings() {
        mockCourse()
        let q = APIQuiz.make(allowed_attempts: 2, question_count: 3, time_limit: 4)
        let qq = Quiz.make(from: q )
        let a = APIAssignment.make( quiz_id: ID(qq.id) )
        api.mock(viewController.presenter!.assignments, value: a)

        load()

        XCTAssertEqual(viewController.quizView?.isHidden, false)
        XCTAssertEqual(viewController.quizAttemptsValueLabel?.text, "2")
        XCTAssertEqual(viewController.quizQuestionsValueLabel?.text, "3")
        XCTAssertEqual(viewController.quizTimeLimitValueLabel?.text, "4min")

        viewController.updateQuizSettings(nil)
        XCTAssertEqual(viewController.quizView?.isHidden, true)
    }

    func testUpdateQuizSettingsNoQuiz() {
        mockCourse()
        let a = APIAssignment.make( quiz_id: nil )
        api.mock(viewController.presenter!.assignments, value: a)

        load()

        XCTAssertEqual(viewController.quizView?.isHidden, true)
    }

    func testUpdateGradeCellNoSubmission() {
        mockCourse()
        let a = APIAssignment.make( submission: nil )
        api.mock(viewController.presenter!.assignments, value: a)

        load()

        XCTAssertTrue(viewController.gradeSection?.isHidden == true)
    }

    func testUpdateGradeCellWorkflowStateUnsubmitted() {
        mockCourse()
        let a = APIAssignment.make(
            submission: .make(
                grade: "10",
                score: 10,
                submission_type: .online_text_entry,
                submitted_at: nil
            )
        )
        api.mock(viewController.presenter!.assignments, value: a)

        load()

        XCTAssertTrue(viewController.gradeSection?.isHidden == true)
    }

    func testUpdateGradeCellWorkflowStateNeedsGrading() {
        mockCourse()
        let assignment = APIAssignment.make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            submission: .make(
                grade: "10",
                grade_matches_current_submission: false,
                score: nil,
                submission_type: .online_text_entry,
                workflow_state: .graded
            )
        )
        api.mock(viewController.presenter!.assignments, value: assignment)
        load()
        XCTAssertTrue(viewController.submittedView?.isHidden == false)
    }

    func testUpdateGradeCellWhenThereIsUploadState() {
        let aa = APIAssignment.make( submission: .make(
            grade: "10",
            score: 10,
            submission_type: .online_text_entry,
            workflow_state: .graded))

        setupFileForSubmittedLabel(uploadError: "error", apiAssignment: aa)
        load()

        XCTAssertEqual(viewController.submittedLabel?.text, "Your new submission did not arrive")
        XCTAssertEqual(viewController.gradeSection?.isHidden, false)
        XCTAssertEqual(viewController.gradedView?.isHidden, false)
        XCTAssertEqual(viewController.gradeStatisticGraphView?.isHidden, true)
        XCTAssertEqual(viewController.submittedView?.isHidden, false)
        XCTAssertEqual(viewController.fileSubmissionButton?.isHidden, false)
        XCTAssertEqual(viewController.submittedDetailsLabel?.isHidden, true)
    }

    func testGradeStaysWhileNewSubmissionIsOnItsWay() {
        let assignment = APIAssignment.make(submission: .make(grade: "10", score: 10, submission_type: .online_upload, workflow_state: .graded))
        setupFileForSubmittedLabel(removeID: true, taskID: "1", apiAssignment: assignment)
        load()

        XCTAssertEqual(viewController.submittedLabel?.text, "Submission Uploading...")
        XCTAssertEqual(viewController.gradeSection?.isHidden, false)
        XCTAssertEqual(viewController.gradedView?.isHidden, false)
        XCTAssertEqual(viewController.submittedView?.isHidden, false)
    }

    func testFailedSubmissionShouldBeANewOneWhenThereIsAnEarlierOne() {
        let assignment = APIAssignment.make(submission: .make(grade: "10", score: 10, submission_type: .online_upload, workflow_state: .graded))
        setupFileForSubmittedLabel(uploadError: "error", apiAssignment: assignment)
        load()

        // WHEN the state comes from a moment before the assignment was there
        viewController.presenter?.onlineUploadState = .failed

        // THEN
        XCTAssertEqual(viewController.presenter?.onlineUploadState, .reSubmissionFailed)
        XCTAssertEqual(viewController.submittedLabel?.text, "Your new submission did not arrive")
    }

    func testUpdateGradeCellWhenThereIsUploadStateAndUnsubmitted() {
        let aa = APIAssignment.make(submission: .make(
            grade: "10",
            score: 10,
            submission_type: .online_text_entry,
            submitted_at: nil,
            workflow_state: .unsubmitted))

        setupFileForSubmittedLabel(uploadError: "error", apiAssignment: aa)
        load()

        XCTAssertEqual(viewController.submittedLabel?.text, "The submission did not arrive")
        XCTAssertEqual(viewController.submissionRubricButtonSection?.isHidden, false)
        XCTAssertEqual(viewController.submissionButton?.isHidden, true)
        XCTAssertEqual(viewController.gradeSection?.isHidden, false)
        XCTAssertEqual(viewController.gradedView?.isHidden, true)
        XCTAssertEqual(viewController.gradeStatisticGraphView?.isHidden, true)
        XCTAssertEqual(viewController.submittedView?.isHidden, false)
        XCTAssertEqual(viewController.fileSubmissionButton?.isHidden, false)
        XCTAssertEqual(viewController.submittedDetailsLabel?.isHidden, true)
    }

    func testUpdateGradeCell() {
        let aa = APIAssignment.make( submission: .make(
            grade: "10",
            score: 10,
            submission_type: .online_text_entry,
            workflow_state: .graded))
        Assignment.make(from: aa, in: databaseClient)

        load()

        XCTAssertEqual(viewController.submittedLabel?.text, "Successfully submitted!")
        XCTAssertEqual(viewController.fileSubmissionButton?.isHidden, true)
        XCTAssertEqual(viewController.submittedView?.isHidden, true)
        XCTAssertEqual(viewController.submittedLabel?.text, "Successfully submitted!")
    }

    func testUpdateUpdateSubmissionLabelsFailedState() {
        setupFileForSubmittedLabel(uploadError: "error")
        load()

        XCTAssertEqual(viewController.submittedLabel?.text, "Your new submission did not arrive")
        XCTAssertEqual(viewController.fileSubmissionButton?.title(for: .normal), "The file is still here. Tap to try again.")

        // WHEN there are several files
        File.make(from: .make(id: "some other id"), batchID: "assignment-\(assignmentID)", uploadError: "error", session: currentSession)
        viewController.presenter?.onlineUpload.refresh()
        viewController.updateSubmissionLabels(state: .failed)
        // THEN
        XCTAssertEqual(viewController.fileSubmissionButton?.title(for: .normal), "The files are still here. Tap to try again.")
    }

    func test_updateSubmissionLabels_whenFileIsTooLarge_shouldSaySoAndNotAskForANewTry() {
        setupFileForSubmittedLabel(uploadError: "The file is too large.")
        load()

        XCTAssertEqual(viewController.fileSubmissionButton?.title(for: .normal), "The file is too large. The file is still here.")
    }

    func test_updateSubmissionLabels_whenAssignmentDoesNotTakeThisKindOfFile_shouldNameTheKindsThatItTakes() {
        setupFileForSubmittedLabel(
            uploadError: "The assignment does not take this kind of file.",
            apiAssignment: .make(
                allowed_extensions: ["m4a", "mp3"],
                course_id: ID(courseID),
                id: ID(assignmentID),
                submission: .make(submission_type: .online_upload, workflow_state: .submitted)
            )
        )
        load()

        XCTAssertEqual(viewController.fileSubmissionButton?.title(for: .normal), "The assignment takes m4a or mp3. The file is still here.")
    }

    func testUpdateSubmissionLabelsWhenAssignmentTakesNothingMore() {
        setupFileForSubmittedLabel(
            uploadError: "This assignment takes no more submissions.",
            apiAssignment: .make(
                course_id: ID(courseID),
                id: ID(assignmentID),
                lock_at: Clock.now - 60,
                submission: .make(submission_type: .online_upload, workflow_state: .submitted)
            )
        )
        load()

        XCTAssertEqual(viewController.submittedLabel?.text, "Your new submission did not arrive")
        XCTAssertEqual(viewController.fileSubmissionButton?.title(for: .normal), "The assignment is closed. The file is still here.")
    }

    func testUpdateSubmissionLabelsWhenServerHasNotTakenAllFiles() {
        setupFileForSubmittedLabel(uploadError: "missing-files|1|2|some name.txt")
        load()

        XCTAssertEqual(viewController.presenter?.onlineUploadState, .missingFiles)
        XCTAssertEqual(viewController.submittedLabel?.text, "Submitted")
        XCTAssertEqual(viewController.fileSubmissionButton?.title(for: .normal), "some name.txt did not arrive.")
        XCTAssertEqual(viewController.fileSubmissionButton?.isHidden, false)
    }

    func testUpdateUpdateSubmissionLabelsUploadingState() {
        setupFileForSubmittedLabel(removeID: true, taskID: "1")
        load()

        XCTAssertEqual(viewController.submittedLabel?.text, "Submission Uploading...")
        XCTAssertEqual(viewController.fileSubmissionButton?.title(for: .normal), "Tap to view progress")
    }

    func testUpdateUpdateSubmissionLabelsStagedState() {
        setupFileForSubmittedLabel(removeID: true)
        load()

        XCTAssertEqual(viewController.submittedLabel?.text, "Not handed in yet")
        XCTAssertEqual(viewController.fileSubmissionButton?.title(for: .normal), "One file is chosen. Tap to continue.")

        // WHEN the person chooses one more
        File.make(from: .make(id: "some other id"), batchID: "assignment-\(assignmentID)", removeID: true, session: currentSession)
        viewController.presenter?.onlineUpload.refresh()
        viewController.presenter?.updateOnlineUpload()
        // THEN
        XCTAssertEqual(viewController.fileSubmissionButton?.title(for: .normal), "2 files are chosen. Tap to continue.")
    }

    func testNeedsGradingAndGraded() {
        let course = APICourse.make(id: ID(courseID))
        api.mock(viewController.presenter!.courses, value: course)
        let assignment = APIAssignment.make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            submission: .make(
                grade: "10",
                grade_matches_current_submission: false,
                score: 10,
                submission_type: .discussion_topic,
                workflow_state: .graded
            )
        )
        api.mock(viewController.presenter!.assignments, value: assignment)
        load()
        drainMainQueue()
        XCTAssertTrue(viewController.submittedView!.isHidden)
        XCTAssertFalse(viewController.gradeSection!.isHidden)
        XCTAssertFalse(viewController.gradedView!.isHidden)
    }

    func testGradedAndResubmitted() {
        let course = APICourse.make(id: ID(courseID))
        api.mock(viewController.presenter!.courses, value: course)
        let assignment = APIAssignment.make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            submission: .make(
                grade: "10",
                grade_matches_current_submission: false,
                score: 10,
                submission_type: .discussion_topic,
                workflow_state: .submitted
            )
        )
        api.mock(viewController.presenter!.assignments, value: assignment)
        load()
        drainMainQueue()
        XCTAssertTrue(viewController.submittedView!.isHidden)
        XCTAssertFalse(viewController.gradeSection!.isHidden)
        XCTAssertFalse(viewController.gradedView!.isHidden)
    }

    func testNeedsGrading() {
        let course = APICourse.make(id: ID(courseID))
        api.mock(viewController.presenter!.courses, value: course)
        let assignment = APIAssignment.make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            submission: .make(
                score: nil,
                submission_type: .discussion_topic,
                workflow_state: .pending_review
            )
        )
        api.mock(viewController.presenter!.assignments, value: assignment)
        load()
        drainMainQueue()
        XCTAssertEqual(viewController.statusLabel?.text, "Submitted")
        XCTAssertFalse(viewController.submittedView!.isHidden)
        XCTAssertFalse(viewController.gradeSection!.isHidden)
        XCTAssertTrue(viewController.gradeStatisticGraphView!.isHidden)
        XCTAssertTrue(viewController.gradedView!.isHidden)
    }

    func testGraded_RestrictQuantitativeData_On_whenNewSubmissionHasFailed_shouldShowOnlyTheFailure() {
        setupFileForSubmittedLabel(uploadError: "error", apiAssignment: .make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            score_statistics: .init(mean: 7, min: 6, max: 9),
            submission: .make(grade: "", score: 0.93, submission_type: .online_upload, workflow_state: .graded)
        ))
        api.mock(
            viewController.presenter!.courses,
            value: .make(id: ID(courseID), settings: .make(restrict_quantitative_data: true))
        )
        load()
        drainMainQueue()

        XCTAssertEqual(viewController.gradeSection?.isHidden, false)
        XCTAssertEqual(viewController.submittedView?.isHidden, false)
        XCTAssertEqual(viewController.submittedLabel?.text, "Your new submission did not arrive")
        XCTAssertEqual(viewController.gradedView?.isHidden, true)
        XCTAssertEqual(viewController.gradeStatisticGraphView?.isHidden, true)
    }

    func testGraded_RestrictQuantitativeData_On_whenNewSubmissionHasArrived_shouldSayOnlyThat() {
        api.mock(
            viewController.presenter!.courses,
            value: .make(id: ID(courseID), settings: .make(restrict_quantitative_data: true))
        )
        api.mock(viewController.presenter!.assignments, value: .make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            submission: .make(
                grade: "",
                grade_matches_current_submission: false,
                score: 0.93,
                submission_type: .online_upload,
                workflow_state: .submitted
            )
        ))
        load()
        drainMainQueue()

        XCTAssertEqual(viewController.gradeSection?.isHidden, false)
        XCTAssertEqual(viewController.gradedView?.isHidden, true)
        XCTAssertEqual(viewController.submittedView?.isHidden, false)
        XCTAssertEqual(viewController.submittedLabel?.text, "Successfully submitted!")
    }

    func testGraded_RestrictQuantitativeData_On() {
        let course = APICourse.make(
            id: ID(courseID),
            settings: .make(restrict_quantitative_data: true)
        )

        api.mock(viewController.presenter!.courses, value: course)
        let assignment = APIAssignment.make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            submission: .make(
                grade: "",
                score: 0.93,
                submission_type: .online_text_entry,
                workflow_state: .graded
            )
        )
        api.mock(viewController.presenter!.assignments, value: assignment)
        load()
        drainMainQueue()
        XCTAssertEqual(viewController.statusLabel?.text, "Graded")
        XCTAssertTrue(viewController.submittedView!.isHidden)
        XCTAssertTrue(viewController.gradeSection!.isHidden)
        XCTAssertTrue(viewController.gradeStatisticGraphView!.isHidden)
    }

    func testNeedsGradingAndExcused() {
        let course = APICourse.make(id: ID(courseID))
        api.mock(viewController.presenter!.courses, value: course)
        let assignment = APIAssignment.make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            submission: .make(
                excused: true,
                workflow_state: .pending_review
            )
        )
        api.mock(viewController.presenter!.assignments, value: assignment)
        load()
        drainMainQueue()
        XCTAssertTrue(viewController.submittedView!.isHidden)
        XCTAssertFalse(viewController.gradeSection!.isHidden)
        XCTAssertFalse(viewController.gradedView!.isHidden)
    }

    func testGraded() {
        let course = APICourse.make(id: ID(courseID))
        api.mock(viewController.presenter!.courses, value: course)
        let assignment = APIAssignment.make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            submission: .make(
                grade: "10",
                score: 10,
                submission_type: .discussion_topic,
                workflow_state: .graded
            )
        )
        api.mock(viewController.presenter!.assignments, value: assignment)
        load()
        drainMainQueue()
        XCTAssertEqual(viewController.statusLabel?.text, "Graded")
        XCTAssertTrue(viewController.submittedView!.isHidden)
        XCTAssertFalse(viewController.gradeSection!.isHidden)
        XCTAssertTrue(viewController.gradeStatisticGraphView!.isHidden)
        XCTAssertFalse(viewController.gradedView!.isHidden)
    }

    func testGradedWithScoreStatistics() {
        let course = APICourse.make(id: ID(courseID))
        api.mock(viewController.presenter!.courses, value: course)
        let assignment = APIAssignment.make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            score_statistics: .init(mean: 5.0, min: 1.0, max: 10.0),
            submission: .make(
                grade: "10",
                score: 10,
                submission_type: .discussion_topic,
                workflow_state: .graded
            )
        )
        api.mock(viewController.presenter!.assignments, value: assignment)
        load()
        drainMainQueue()
        XCTAssertTrue(viewController.submittedView!.isHidden)
        XCTAssertFalse(viewController.gradeSection!.isHidden)
        XCTAssertFalse(viewController.gradeStatisticGraphView!.isHidden)
        XCTAssertFalse(viewController.gradedView!.isHidden)
    }

    func testUnsubmittedAndGradeRemoved() {
        let course = APICourse.make(id: ID(courseID))
        api.mock(viewController.presenter!.courses, value: course)
        let assignment = APIAssignment.make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            submission: .make(
                grade: nil,
                score: nil,
                submission_type: nil,
                submitted_at: nil,
                workflow_state: .graded
            )
        )
        api.mock(viewController.presenter!.assignments, value: assignment)
        load()
        drainMainQueue()
        XCTAssertTrue(viewController.submittedView!.isHidden)
        XCTAssertTrue(viewController.gradeSection!.isHidden)
        XCTAssertTrue(viewController.gradedView!.isHidden)

    }

    func testGradedToNotGraded() {
        let course = APICourse.make(id: ID(courseID))
        api.mock(viewController.presenter!.courses, value: course)
        let assignment = APIAssignment.make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            points_possible: nil,
            submission: .make(
                grade: "10",
                score: 10,
                submission_type: .discussion_topic,
                workflow_state: .graded
            )
        )
        api.mock(viewController.presenter!.assignments, value: assignment)
        load()
        drainMainQueue()
        XCTAssertTrue(viewController.submittedView!.isHidden)
        XCTAssertTrue(viewController.gradeSection!.isHidden)
        XCTAssertTrue(viewController.gradeStatisticGraphView!.isHidden)
    }

    // MARK: - Due dates

    func test_updateDueDates_shouldCallDateTextsProvider() {
        let assignment = makeAssignment(id: assignmentID)
        load()

        viewController.update(assignment: assignment, quiz: nil, submission: nil, baseURL: nil)

        XCTAssertEqual(dateTextsProvider.dueDateItemsCallsCount, 1)
        XCTAssertEqual(dateTextsProvider.dueDateItemsInput?.id, assignmentID)
    }

    func test_updateDueDates_whenProviderReturnsOneDueDate_shouldPopulateFirstDueDateSectionOnly() {
        dateTextsProvider.dueDateItemsResult = [
            .init(title: "title 1", date: "date 1")
        ]
        let assignment = makeAssignment(id: assignmentID)
        load()

        viewController.update(assignment: assignment, quiz: nil, submission: nil, baseURL: nil)

        XCTAssertEqual(viewController.dueSection1?.header.text, "title 1")
        XCTAssertEqual(viewController.dueSection1?.subHeader.text, "date 1")
        XCTAssertEqual(viewController.dueSection2?.header.text, nil)
        XCTAssertEqual(viewController.dueSection2?.subHeader.text, nil)
    }

    func test_updateDueDates_whenProviderReturnsTwoDueDates_shouldPopulateBothDueDateSections() {
        dateTextsProvider.dueDateItemsResult = [
            .init(title: "title 1", date: "date 1"),
            .init(title: "title 2", date: "date 2")
        ]
        let assignment = makeAssignment(id: assignmentID)
        load()

        viewController.update(assignment: assignment, quiz: nil, submission: nil, baseURL: nil)

        XCTAssertEqual(viewController.dueSection1?.header.text, "title 1")
        XCTAssertEqual(viewController.dueSection1?.subHeader.text, "date 1")
        XCTAssertEqual(viewController.dueSection2?.header.text, "title 2")
        XCTAssertEqual(viewController.dueSection2?.subHeader.text, "date 2")
    }

    func test_updateDueDates_whenProviderReturnsNoDueDates_shouldNotPopulateDueDateSections() {
        dateTextsProvider.dueDateItemsResult = []
        let assignment = makeAssignment(id: assignmentID)
        load()

        viewController.update(assignment: assignment, quiz: nil, submission: nil, baseURL: nil)

        XCTAssertEqual(viewController.dueSection1?.header.text, nil)
        XCTAssertEqual(viewController.dueSection1?.subHeader.text, nil)
        XCTAssertEqual(viewController.dueSection2?.header.text, nil)
        XCTAssertEqual(viewController.dueSection2?.subHeader.text, nil)
    }

    // MARK: - Round button of a child's view

    func test_scrollView_whenAnotherPersonIsShown_shouldLeaveRoomForRoundButton() {
        env.currentSession = .make(masquerader: URL(string: "https://some.domain.com/users/7"))

        load()

        XCTAssertEqual(viewController.scrollView?.contentInset.bottom, ActAsUserWindow.roomForButton)
        XCTAssertNotEqual(viewController.scrollView?.contentInset.bottom, 0)
        XCTAssertEqual(viewController.fixedBottomBar, viewController.submitAssignmentButton)
    }

    // MARK: - Notice of the open page

    func test_noticeRefresh_shouldGetResultOntoThePage() {
        mockCourse()
        let assignments = viewController.presenter!.assignments
        api.mock(assignments, value: .make(id: ID(assignmentID), submission: .make(submitted_at: Date(), workflow_state: .submitted)))
        load()
        XCTAssertNotNil(viewController.noticeRefresh)
        let before = viewController.presenter?.news

        api.mock(assignments, value: .make(id: ID(assignmentID), submission: .make(
            grade: "7", score: 7, submitted_at: Date(), workflow_state: .graded
        )))
        let refreshed = expectation(description: "refreshed once")
        viewController.presenter?.refresh { refreshed.fulfill() }
        wait(for: [refreshed], timeout: 2)

        XCTAssertNotNil(before)
        XCTAssertNotEqual(viewController.presenter?.news, before)
    }

    // MARK: - Fault of a hand-in

    func test_showsFault_shouldBeTrueOnlyForFailedHandInOfThisAssignment() {
        load()

        for state in [OnlineUploadState.failed, .reSubmissionFailed] {
            viewController.presenter?.onlineUploadState = state
            viewController.submittedView?.isHidden = false
            XCTAssertEqual(viewController.showsFault(ofHandInTo: assignmentID), true)
            XCTAssertEqual(viewController.showsFault(ofHandInTo: "42"), false)
        }

        // WHEN the row with the fault is not there
        viewController.submittedView?.isHidden = true
        // THEN
        XCTAssertEqual(viewController.showsFault(ofHandInTo: assignmentID), false)

        for state in [OnlineUploadState.staged, .uploading, .completed] {
            viewController.presenter?.onlineUploadState = state
            viewController.submittedView?.isHidden = false
            XCTAssertEqual(viewController.showsFault(ofHandInTo: assignmentID), false)
        }
    }

    // MARK: - Private helpers

    private func setupFileForSubmittedLabel(removeID: Bool = false, taskID: String? = nil, uploadError: String? = nil, apiAssignment: APIAssignment? = nil) {
        let course = APICourse.make(id: ID(courseID))
        api.mock(viewController.presenter!.courses, value: course)
        let assignment = apiAssignment ?? APIAssignment.make(
            course_id: ID(courseID),
            id: ID(assignmentID),
            submission: .make(
                grade: "10",
                grade_matches_current_submission: false,
                score: 10,
                submission_type: .discussion_topic,
                workflow_state: .graded
            )
        )
        File.make(assignmentID: assignmentID, batchID: "assignment-\(assignmentID)",
            removeID: removeID, taskID: taskID, uploadError: uploadError, session: currentSession)
        api.mock(viewController.presenter!.assignments, value: assignment)
        XCTAssertEqual(viewController.presenter?.onlineUpload.count, 1)
    }

    private func mockCourse() {
        let course = APICourse.make(id: ID(courseID))
        api.mock(viewController.presenter!.courses, value: course)
    }

    private func makeAssignment(id: String) -> Assignment {
        Assignment.make(
            from: .make(id: ID(id)),
            in: databaseClient
        )
    }
}
