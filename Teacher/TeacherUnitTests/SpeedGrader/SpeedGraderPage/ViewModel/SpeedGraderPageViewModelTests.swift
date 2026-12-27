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

import Combine
import SwiftUI
import TestsFoundation
import XCTest
@testable import Core
@testable import Teacher

class SpeedGraderPageViewModelTests: TeacherTestCase {

    private static let testData = (
        submissionId: "some submissionId",
        placeholder: ""
    )
    private lazy var testData = Self.testData

    private var testee: SpeedGraderPageViewModel!

    private var assignment: Assignment!
    private var submission: Submission!

    private var gradeStatusInteractorMock: GradeStatusInteractorMock!
    private var submissionWordCountInteractor: SubmissionWordCountInteractorMock!
    private var customGradebookColumnsInteractor: CustomGradebookColumnsInteractorMock!
    private var rubricGradingInteractor: RubricGradingInteractorMock!
    private var shownUserID: PassthroughSubject<String, Never>!

    override func setUp() {
        super.setUp()

        shownUserID = .init()

        assignment = Assignment(context: databaseClient)

        submission = Submission(context: databaseClient)
        submission.id = testData.submissionId

        gradeStatusInteractorMock = .init()
        submissionWordCountInteractor = .init()
        customGradebookColumnsInteractor = .init()
        rubricGradingInteractor = .init()
    }

    override func tearDown() {
        assignment = nil
        submission = nil
        gradeStatusInteractorMock = nil
        submissionWordCountInteractor = nil
        customGradebookColumnsInteractor = nil
        rubricGradingInteractor = nil
        shownUserID = nil
        testee = nil
        super.tearDown()
    }

    func test_initialValues() {
        let testee = makeViewModel()

        XCTAssertEqual(testee.selectedAttempt, submission)
        XCTAssertEqual(testee.isDetailsTabEmpty, true)
    }

    // MARK: - contextColor

    func test_contextColor() {
        let publisher = PassthroughSubject<Color, Never>()

        let testee = makeViewModel(contextColor: publisher.eraseToAnyPublisher())
        XCTAssertEqual(testee.contextColor.hexString, Brand.shared.primary.hexString)

        publisher.send(.green)
        XCTAssertEqual(testee.contextColor.hexString, Color.green.hexString)
    }

    // MARK: - isDetailsTabEmpty

    func test_isDetailsTabEmpty() {
        let studentNotesEntries = PassthroughSubject<[StudentNotesEntry], Error>()
        let wordCount = PassthroughSubject<Int?, Error>()
        customGradebookColumnsInteractor.getStudentNotesEntriesOutput = studentNotesEntries.eraseToAnyPublisher()
        submissionWordCountInteractor.getWordCountOutput = wordCount.eraseToAnyPublisher()

        testee = makeViewModel()
        XCTAssertEqual(testee.isDetailsTabEmpty, true)

        // add student notes
        studentNotesEntries.send([.make()])
        waitUntil(shouldFail: true) { testee.isDetailsTabEmpty == false }

        // clear student notes
        studentNotesEntries.send([])
        waitUntil(shouldFail: true) { testee.isDetailsTabEmpty == true }

        // add word count
        wordCount.send(42)
        waitUntil(shouldFail: true) { testee.isDetailsTabEmpty == false }

        // clear word count
        wordCount.send(nil)
        waitUntil(shouldFail: true) { testee.isDetailsTabEmpty == true }

        // add everything
        studentNotesEntries.send([.make()])
        wordCount.send(42)
        waitUntil(shouldFail: true) { testee.isDetailsTabEmpty == false }

        // clear everything
        studentNotesEntries.send([])
        wordCount.send(nil)
        waitUntil(shouldFail: true) { testee.isDetailsTabEmpty == true }
    }

    func test_isDetailsTabEmpty_whenThereIsAFile_shouldOfferToShareIt() {
        submission.type = .online_upload
        submission.attachments = [.save(.make(contentType: "audio/mp4", mime_class: "audio"), in: databaseClient)]

        testee = makeViewModel()

        XCTAssertEqual(testee.isDetailsTabEmpty, false)
        XCTAssertEqual(testee.fileSharer.title, "Share Recording")
    }

    // MARK: - Recording

    func test_recording_whenTheHandInIsAFile_shouldBeThereOnlyForSound() {
        let url = URL.make("https://some.domain.com/some_file")
        submission.type = .online_upload
        submission.attachments = [
            .save(.make(id: "1", contentType: "audio/mp4", url: url, mime_class: "audio"), in: databaseClient),
            .save(.make(id: "2", contentType: "image/jpeg", mime_class: "image"), in: databaseClient)
        ]

        testee = makeViewModel()
        XCTAssertEqual(testee.recording, .init(id: "1", url: url))

        // WHEN
        testee.didSelectFile(fileId: "2")
        // THEN
        XCTAssertEqual(testee.recording, nil)
    }

    func test_recording_whenItWasMadeInCanvas_shouldBeThereOnlyForSound() {
        let url = URL.make("https://some.domain.com/some_media")
        submission.type = .media_recording

        // WHEN
        submission.mediaComment = .save(.make(content_type: "audio/mp4", media_id: "7", media_type: .audio, url: url), in: databaseClient)
        testee = makeViewModel()
        // THEN
        XCTAssertEqual(testee.recording, .init(id: "7", url: url))

        // WHEN
        submission.mediaComment = .save(.make(media_type: .video), in: databaseClient)
        testee = makeViewModel()
        // THEN
        XCTAssertEqual(testee.recording, nil)
    }

    func test_selectedAttemptOfAll_whenThereIsOneAttempt_shouldBeNil() {
        testee = makeViewModel()

        XCTAssertEqual(testee.selectedAttemptOfAll, nil)
    }

    func test_studentName_shouldBeTheOneOfTheLineAboveThePage() {
        submission.user = User.save(.make(name: "name 1", short_name: "name 1"), in: databaseClient)
        testee = makeViewModel()
        XCTAssertEqual(testee.studentName, "name 1")

        // WHEN the names are hidden
        assignment.anonymizeStudents = true
        // THEN
        XCTAssertEqual(testee.studentName, "Student")
    }

    // MARK: - Another page loads the hand-ins again

    func test_handIn_whenItIsMadeNew_shouldStayOpenWithItsFileAndSound() throws {
        let url = URL.make("https://some.domain.com/some_file")
        api.mock(url: url, data: Data("some sound".utf8))
        let handIn = APISubmission.make(
            assignment_id: "7",
            attachments: [
                .make(id: "1", contentType: "audio/mp4", url: url, mime_class: "audio"),
                .make(id: "2", contentType: "image/jpeg", mime_class: "image")
            ],
            attempt: 1,
            id: testData.submissionId,
            submission_type: .online_upload,
            user: .make(id: "3", name: "name 1", short_name: "name 1"),
            user_id: "3"
        )
        useAssignment(.make(id: "7"))
        submission = .make(from: handIn, in: databaseClient)
        testee = makeViewModel()
        testee.recordingPlayer.load(try XCTUnwrap(testee.recording))
        drainMainQueue()
        testee.recordingPlayer.playOrPause()

        // WHEN
        databaseClient.delete([submission!])
        try databaseClient.save()
        drainMainQueue()
        submission = .make(from: handIn, in: databaseClient)
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.submission === submission, true)
        XCTAssertEqual(testee.selectedAttempt === submission, true)
        XCTAssertEqual(testee.studentName, "name 1")
        XCTAssertEqual(testee.recording, .init(id: "1", url: url))
        XCTAssertEqual(testee.recordingPlayer.isPlaying, true)

        // WHEN
        testee.didSelectFile(fileId: "2")
        // THEN
        XCTAssertEqual(testee.selectedFile?.id, "2")
        XCTAssertEqual(testee.selectedFileNumber, 2)
        XCTAssertEqual(testee.recording, nil)
        XCTAssertNotNil(testee.fileSharer.title)
    }

    func test_handIn_whenItIsMadeNew_shouldKeepTheChosenFile() throws {
        let handIn = APISubmission.make(
            assignment_id: "7",
            attachments: [.make(id: "1"), .make(id: "2")],
            attempt: 1,
            submission_type: .online_upload,
            user_id: "3"
        )
        useAssignment(.make(id: "7"))
        submission = .make(from: handIn, in: databaseClient)
        testee = makeViewModel()
        drainMainQueue()
        testee.didSelectFile(fileId: "2")

        // WHEN
        databaseClient.delete([submission!])
        try databaseClient.save()
        submission = .make(from: handIn, in: databaseClient)
        drainMainQueue()

        // THEN
        XCTAssertEqual(testee.selectedAttempt === submission, true)
        XCTAssertEqual(testee.selectedFile?.id, "2")
    }

    func test_handIn_whenTheFirstOneComes_shouldOpen() {
        useAssignment(.make(id: "7"))
        submission = .make(from: .make(assignment_id: "7", submitted_at: nil, user_id: "3"), in: databaseClient)
        testee = makeViewModel()
        drainMainQueue()
        XCTAssertEqual(testee.hasSubmissions, false)

        // WHEN the app reads this student again
        let read = GetSubmission(context: .course("1"), assignmentID: "7", userID: "3")
        api.mock(read, value: .make(assignment_id: "7", attempt: 1, submission_type: .online_text_entry, user_id: "3"))
        read.fetch(environment: environment, force: true)
        drainMainQueue()

        // THEN
        XCTAssertEqual(testee.hasSubmissions, true)
        XCTAssertEqual(testee.selectedAttemptNumber, 1)
        XCTAssertEqual(testee.selectedAttempt.type, .online_text_entry)
        XCTAssertEqual(testee.selectedAttempt === testee.submission, true)
        XCTAssertEqual((databaseClient.fetch(NSPredicate(format: "userID == %@", "3")) as [Submission]).count, 1)
    }

    /// The page of the student loads all hand-ins of the student again.
    func test_page_afterThePageOfTheStudent_shouldChangeTheFileAndSendPointsAndTheMatrix() throws {
        let task = APIAssignment.make(
            course_id: "1",
            id: "7",
            rubric: [.make(id: "c1", ratings: [.make(id: "r0", points: 0), .make(id: "r1", points: 1)])]
        )
        let handIn = APISubmission.make(
            assignment: task,
            assignment_id: "7",
            attachments: [
                .make(id: "1", contentType: "audio/mp4", mime_class: "audio"),
                .make(id: "2", contentType: "image/jpeg", mime_class: "image")
            ],
            attempt: 1,
            submission_type: .online_upload,
            user: .make(id: "3", name: "name 1", short_name: "name 1"),
            user_id: "3"
        )
        useAssignment(task)
        submission = .make(from: handIn, in: databaseClient)
        testee = SpeedGraderAssembly.makePageViewModel(
            context: .course("1"),
            assignment: assignment,
            submission: submission,
            gradingScheme: nil,
            contextColor: Publishers.typedEmpty(),
            gradeStatusInteractor: gradeStatusInteractorMock,
            submissionWordCountInteractor: submissionWordCountInteractor,
            customGradebookColumnsInteractor: customGradebookColumnsInteractor,
            shownUserID: shownUserID.eraseToAnyPublisher(),
            env: environment
        )
        drainMainQueue()
        XCTAssertEqual(testee.recording?.id, "1")

        // WHEN the page of the student opens and closes
        let answer = api.mock(GetSubmissionsForStudent(context: .course("1"), studentID: "3"), value: [handIn])
        answer.suspend()
        let studentPage = ContextCardViewModel(courseID: "1", userID: "3", currentUserID: "42", env: environment)
        studentPage.viewAppeared()
        XCTAssertEqual(answer.queue.count, 1)
        answer.resume()
        drainMainQueue()
        testee.didSelectFile(fileId: "2")
        // THEN
        XCTAssertEqual(testee.selectedFile?.id, "2")
        XCTAssertEqual(testee.selectedFileNumber, 2)
        XCTAssertEqual(testee.studentName, "name 1")

        // WHEN
        var bodies: [PutSubmissionGradeRequest.Body?] = []
        api.mock(PutSubmissionGradeRequest(courseID: "1", assignmentID: "7", userID: "3")) { request in
            bodies.append(request.httpBody.flatMap { try? APIJSONDecoder().decode(PutSubmissionGradeRequest.Body.self, from: $0) })
            return (nil, nil, nil)
        }
        testee.gradeViewModel.setPointsGrade(2)
        testee.rubricsViewModel.criterionViewModels.first?.ratingViewModels.last?.isSelected = true
        drainMainQueue()
        // THEN
        XCTAssertEqual(bodies.compactMap { $0?.submission?.posted_grade }, ["2.0"])
        XCTAssertEqual(bodies.compactMap { $0?.rubric_assessment }, [["c1": .init(points: 1, rating_id: "r1")]])
    }

    // MARK: - Swipe to another student

    func test_shownUserID_whenItIsAnotherStudent_shouldStopTheDownloadOfTheFile() {
        let url = URL.make("https://some.domain.com/some_file")
        submission.userID = "1"
        submission.type = .online_upload
        submission.attachments = [.save(.make(id: "some_new_file", url: url), in: databaseClient)]
        testee = makeViewModel()
        let download = api.mockDownload(url)
        download.suspend()
        let page = UIViewController()
        testee.fileSharer.share(from: page)
        ((router.presented as? UIAlertController)?.actions.last as? AlertAction)?.handler?(AlertAction())
        XCTAssertEqual(testee.fileSharer.isPreparing, true)

        // WHEN the teacher comes back to this student
        shownUserID.send("1")
        // THEN
        XCTAssertEqual(testee.fileSharer.isPreparing, true)

        // WHEN
        shownUserID.send("2")
        // THEN
        XCTAssertEqual(testee.fileSharer.isPreparing, false)
        withExtendedLifetime(page) {}
    }

    func test_shownUserID_whenItIsThisStudent_shouldReadTheMatrix() {
        submission.userID = "1"
        testee = makeViewModel()

        shownUserID.send("2")
        XCTAssertEqual(rubricGradingInteractor.readCount, 0)

        shownUserID.send("1")
        XCTAssertEqual(rubricGradingInteractor.readCount, 1)
    }

    func test_recordingPlayer_whenTheTeacherLeavesThePage_shouldStop() throws {
        let url = URL.make("https://some.domain.com/some_file")
        api.mock(url: url, data: Data("some sound".utf8))
        submission.userID = "1"
        submission.type = .online_upload
        submission.attachments = [.save(.make(contentType: "audio/mp4", url: url, mime_class: "audio"), in: databaseClient)]
        testee = makeViewModel()
        testee.recordingPlayer.load(try XCTUnwrap(testee.recording))
        drainMainQueue()

        // WHEN the teacher swipes to another student
        testee.recordingPlayer.playOrPause()
        XCTAssertEqual(testee.recordingPlayer.isPlaying, true)
        shownUserID.send("2")
        // THEN
        XCTAssertEqual(testee.recordingPlayer.isPlaying, false)

        // WHEN the page closes
        testee.recordingPlayer.playOrPause()
        testee.stop()
        // THEN
        XCTAssertEqual(testee.recordingPlayer.isPlaying, false)
    }

    func test_stop_whenAPointInTheMatrixWasNoNumber_shouldSayThatItIsNotSaved() {
        useAssignment(.make(id: "7", rubric: [.make(id: "c1")]))
        submission = .make(from: .make(assignment_id: "7", user_id: "3"), in: databaseClient)
        var lines: [String] = []
        testee = makeViewModel { line, _ in lines.append(line) }

        testee.rubricsViewModel.criterionViewModels.first?.setPointsFromTextField("2,,5")
        XCTAssertEqual(lines, [])
        testee.stop()

        XCTAssertEqual(lines, ["The rubric for a student was not saved."])
    }

    // MARK: - Another choice while a number is typed

    func test_statusMenu_whenTheStudentIsExcused_shouldTakeThePlaceOfATypedNumber() {
        gradeStatusInteractorMock.gradeStatuses = [.missing, .late, .excused]
        testee = makeViewModel()

        // WHEN the status does not change the result
        testee.gradeStatusViewModel.didSelectGradeStatus.send(OptionItem(id: "late", title: "some title"))
        // THEN
        XCTAssertEqual(testee.gradeViewModel.otherChoiceCount, 0)

        // WHEN
        testee.gradeStatusViewModel.didSelectGradeStatus.send(OptionItem(id: "excused", title: "some title"))
        // THEN
        XCTAssertEqual(testee.gradeViewModel.otherChoiceCount, 1)
    }

    func test_statusMenu_afterAResultWasRefused_shouldTakeItsPlaceOnlyWithExcused() {
        let gradeInteractor = GradeInteractorMock()
        gradeStatusInteractorMock.gradeStatuses = [.missing, .late, .excused]
        testee = makeViewModel(gradeInteractor: gradeInteractor)
        testee.gradeViewModel.setPointsGrade(7)
        gradeInteractor.answer(.failure(NSError.internalError()))
        waitUntil(shouldFail: true) { testee.gradeViewModel.gradeNotSavedMessage != nil }

        // WHEN the status sets no result
        testee.gradeStatusViewModel.didSelectGradeStatus.send(OptionItem(id: "missing", title: "some title"))
        // THEN the server still has none
        XCTAssertNotNil(testee.gradeViewModel.gradeNotSavedMessage)

        // WHEN
        gradeInteractor.reset()
        testee.gradeStatusViewModel.didSelectGradeStatus.send(OptionItem(id: "excused", title: "some title"))
        testee.gradeViewModel.gradeSavingRetryTapped()
        // THEN
        XCTAssertEqual(testee.gradeViewModel.gradeNotSavedMessage, nil)
        XCTAssertEqual(gradeInteractor.saveGradeCalled, false)
    }

    func test_statusMenu_whenNothingGoesOutForTheSameChoice_shouldNotForgetTheNumberThatWaits() {
        let gradeInteractor = GradeInteractorMock()
        gradeStatusInteractorMock.gradeStatuses = [.excused]
        testee = makeViewModel(gradeInteractor: gradeInteractor)
        testee.gradeViewModel.setPointsGrade(5)
        testee.gradeViewModel.setPointsGrade(7)
        let choiceCount = testee.gradeViewModel.otherChoiceCount

        // WHEN
        testee.gradeStatusViewModel.didSelectGradeStatus.send(testee.gradeStatusViewModel.selectedOption)
        gradeInteractor.answer()

        // THEN
        waitUntil(shouldFail: true) { gradeInteractor.lastGrade == "7.0" }
        XCTAssertEqual(testee.gradeViewModel.otherChoiceCount, choiceCount)
        XCTAssertEqual(gradeStatusInteractorMock.updateSubmissionGradeStatusCalled, false)
    }

    func test_stepOfTheMatrix_shouldTakeThePlaceOfATypedNumberOnlyIfTheMatrixSetsTheResult() {
        let criterion = APIRubricCriterion.make(id: "c1", ratings: [.make(id: "r0", points: 0), .make(id: "r1", points: 1)])

        for setsResult in [true, false] {
            useAssignment(.make(id: "7", rubric: [criterion], use_rubric_for_grading: setsResult))
            submission = .make(from: .make(assignment_id: "7", user_id: "3"), in: databaseClient)
            testee = makeViewModel()

            testee.rubricsViewModel.criterionViewModels.first?.ratingViewModels.last?.isSelected = true

            XCTAssertEqual(testee.gradeViewModel.otherChoiceCount, setsResult ? 1 : 0)

            testee.rubricsViewModel.criterionViewModels.first?.setPointsFromTextField("7")

            XCTAssertEqual(testee.gradeViewModel.otherChoiceCount, setsResult ? 2 : 0)
        }
    }

    func test_newerChoice_afterANumberThatWasNotSaved_shouldTakeItsPlace() {
        let gradeInteractor = GradeInteractorMock()
        gradeStatusInteractorMock.gradeStatuses = [.missing, .excused]
        useAssignment(.make(
            id: "7",
            rubric: [.make(id: "c1", ratings: [.make(id: "r0", points: 0), .make(id: "r1", points: 1)])],
            use_rubric_for_grading: true
        ))
        submission = .make(from: .make(assignment_id: "7", user_id: "3"), in: databaseClient)
        testee = makeViewModel(gradeInteractor: gradeInteractor)
        let excuse = { self.testee.gradeStatusViewModel.didSelectGradeStatus.send(OptionItem(id: "excused", title: "some title")) }
        let tapStep = { self.testee.rubricsViewModel.criterionViewModels.first?.ratingViewModels.last?.isSelected = true }

        for choose in [excuse, tapStep] {
            testee.gradeViewModel.setGradeFromTextField("5", inputType: .points)
            gradeInteractor.answer(.failure(NSError.internalError()))
            waitUntil(shouldFail: true) { testee.gradeSavingStatePublisher.value == .failure }

            // WHEN
            gradeInteractor.reset()
            choose()
            // THEN
            XCTAssertEqual(testee.gradeSavingStatePublisher.value, .idle)

            // WHEN the old mark would still be there
            testee.gradeViewModel.gradeSavingRetryTapped()
            testee.gradeViewModel.sendTextAgainIfNotSaved("5", inputType: .points)
            // THEN
            XCTAssertEqual(gradeInteractor.saveGradeCalled, false)
        }
    }

    // MARK: - Swipe away and back while a result is on its way

    func test_page_thatOpensAgain_shouldShowTheResultOnItsWayAndTheMarkOfItsFailure() {
        gradeStatusInteractorMock.gradeStatuses = [.missing, .excused]
        useAssignment(.make(course_id: "1", id: "7"))
        submission = .make(from: .make(assignment_id: "7", user_id: "3"), in: databaseClient)
        var sent: [String?] = []
        let answer = api.mock(withData: PutSubmissionGradeRequest(courseID: "1", assignmentID: "7", userID: "3")) { request in
            let body = request.httpBody.flatMap { try? APIJSONDecoder().decode(PutSubmissionGradeRequest.Body.self, from: $0) }
            sent.append(body?.submission?.posted_grade)
            return (nil, nil, NSError.internalError())
        }
        answer.suspend()
        testee = makeLivePage()
        testee.gradeViewModel.setGradeFromTextField("5", inputType: .points)
        testee.gradeViewModel.setGradeFromTextField("7", inputType: .points)

        // WHEN the teacher swipes away and back
        shownUserID.send("4")
        testee = makeLivePage()
        shownUserID.send("3")
        // THEN
        XCTAssertEqual(testee.gradeSavingStatePublisher.value, .saving)
        XCTAssertEqual(testee.gradeViewModel.unsavedText(inputType: .points), "7")

        // WHEN
        answer.resume()
        waitUntil(5, shouldFail: true) { testee.gradeSavingStatePublisher.value == .failure }
        // THEN one went out after the other, and the field keeps the newest
        XCTAssertEqual(sent, ["5.0", "7.0"])
        XCTAssertEqual(testee.gradeViewModel.unsavedText(inputType: .points), "7")

        // WHEN
        testee.gradeStatusViewModel.didSelectGradeStatus.send(OptionItem(id: "excused", title: "some title"))
        // THEN
        XCTAssertEqual(testee.gradeSavingStatePublisher.value, .idle)
        XCTAssertEqual(testee.gradeViewModel.unsavedText(inputType: .points), nil)
    }

    func test_page_ofTheNextStudent_shouldNotSayThatTheResultOfAnotherOneIsNotSaved() {
        useAssignment(.make(course_id: "1", id: "7"))
        submission = .make(from: .make(assignment_id: "7", id: "31", user_id: "3"), in: databaseClient)
        api.mock(withData: PutSubmissionGradeRequest(courseID: "1", assignmentID: "7", userID: "3")) { _ in (nil, nil, NSError.internalError()) }
        testee = makeLivePage()
        testee.gradeViewModel.setGradeFromTextField("7", inputType: .points)
        waitUntil(5, shouldFail: true) { testee.gradeViewModel.gradeNotSavedMessage != nil }

        submission = .make(from: .make(assignment_id: "7", id: "41", user_id: "4"), in: databaseClient)
        let next = makeLivePage()

        XCTAssertEqual(next.gradeViewModel.gradeNotSavedMessage, nil)
        XCTAssertEqual(next.gradeSavingStatePublisher.value, .idle)
        XCTAssertNotNil(testee.gradeViewModel.gradeNotSavedMessage)
    }

    func test_didDisappear_whenThePageComesBackAtOnce_shouldSayNothing() {
        let gradeInteractor = GradeInteractorMock()
        var lines: [String] = []
        testee = makeViewModel(gradeInteractor: gradeInteractor, sayGradeOnOtherPage: { line, _ in lines.append(line) })
        testee.gradeViewModel.setPointsGrade(5)
        gradeInteractor.answer(.failure(NSError.internalError()))
        waitUntil(shouldFail: true) { testee.gradeSavingStatePublisher.value == .failure }

        // WHEN the iPad turns
        testee.didDisappear()
        testee.didAppear()
        let isOver = expectation(description: "The time to come back is over")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { isOver.fulfill() }
        wait(for: [isOver], timeout: 5)
        // THEN
        XCTAssertEqual(lines, [])

        // WHEN the page closes
        testee.didDisappear()
        // THEN
        waitUntil(5, shouldFail: true) { lines.count == 1 }
    }

    func test_didDisappear_whenTheMatrixFailsBeforeThePageIsGone_shouldSayALineAndShowNoAlert() {
        var lines: [String] = []
        testee = makeViewModel { line, _ in lines.append(line) }

        // WHEN
        testee.didDisappear()
        rubricGradingInteractor.showSaveError.send(NSError.internalError())
        // THEN
        XCTAssertEqual(lines, ["The rubric for a student was not saved."])
        XCTAssertEqual(router.viewControllerCalls.count, 0)

        // WHEN the page has come back
        testee.didAppear()
        rubricGradingInteractor.showSaveError.send(NSError.internalError())
        // THEN
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(router.viewControllerCalls.count, 1)
    }

    func test_didDisappear_whenAMessageClosesWithItsPage_shouldStillSayIt() {
        var lines: [String] = []
        testee = makeViewModel(sayGradeOnOtherPage: { line, _ in lines.append(line) })
        testee.gradeViewModel.setGradeFromTextField("2,,5", inputType: .points)

        testee.didDisappear()
        testee.gradeViewModel.isShowingErrorAlert = false

        waitUntil(5, shouldFail: true) { lines.count == 1 }
    }

    func test_didAppear_whenAnotherStudentIsShown_shouldNotCountAsShown() {
        submission.userID = "3"
        var lines: [String] = []
        testee = makeViewModel(sayGradeOnOtherPage: { line, _ in lines.append(line) })

        // WHEN the page stands beside the shown one
        shownUserID.send("4")
        testee.didAppear()
        testee.gradeViewModel.setGradeFromTextField("2,,5", inputType: .points)
        // THEN nobody would see a message on it
        XCTAssertEqual(lines.count, 1)

        // WHEN
        shownUserID.send("3")
        testee.gradeViewModel.setGradeFromTextField("2,,5", inputType: .points)
        // THEN
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(testee.gradeViewModel.isShowingErrorAlert, true)
    }

    // MARK: - Name of the student

    func test_studentFile_shouldHaveTheNameOnlyIfTheTeacherMayKnowIt() {
        submission.user = User.save(.make(name: "name 1"), in: databaseClient)
        XCTAssertEqual(submission.studentFile(.file, assignment: assignment).studentName, "name 1")

        // WHEN a group has handed it in
        submission.groupID = "7"
        // THEN
        XCTAssertEqual(submission.studentFile(.file, assignment: assignment).studentName, nil)

        // WHEN only the app knows the group
        submission.groupID = nil
        submission.fetchedGroup = .init(id: "7", name: "some group")
        // THEN
        XCTAssertEqual(submission.studentFile(.file, assignment: assignment).studentName, nil)

        // WHEN the names are hidden
        submission.fetchedGroup = nil
        assignment.anonymizeStudents = true
        // THEN
        XCTAssertEqual(submission.studentFile(.file, assignment: assignment).studentName, nil)
    }

    // MARK: - Focus

    func test_giveUpFocus_shouldComeBeforeEachChangeThatThePersonMakes() {
        submission.type = .online_upload
        submission.attachments = [.save(.make(id: "1"), in: databaseClient), .save(.make(id: "2"), in: databaseClient)]
        testee = makeViewModel()
        var openFiles: [String?] = []
        testee.giveUpFocus = { [unowned self] in openFiles.append(testee.selectedFile?.id) }

        // WHEN
        testee.didSelectFile(fileId: "2")
        // THEN
        XCTAssertEqual(openFiles, ["1"])

        // WHEN
        testee.didSelectAttempt(attemptNumber: 0)
        // THEN
        XCTAssertEqual(openFiles, ["1", "2"])
    }

    func test_giveUpFocus_whenTheFirstHandInComes_shouldNotDisturbTheComment() {
        useAssignment(.make(id: "7"))
        submission = .make(from: .make(assignment_id: "7", submitted_at: nil, user_id: "3"), in: databaseClient)
        testee = makeViewModel()
        drainMainQueue()
        var count = 0
        testee.giveUpFocus = { count += 1 }

        Submission.make(from: .make(assignment_id: "7", attempt: 1, submission_type: .online_text_entry, user_id: "3"), in: databaseClient)
        drainMainQueue()

        XCTAssertEqual(testee.selectedAttemptNumber, 1)
        XCTAssertEqual(count, 0)
    }

    /// SwiftUI takes the whole viewer away then.
    func test_page_whenTheOldFileHasTheFocus_shouldOpenARecordingOrAText() throws {
        let url = URL.make("https://some.domain.com/some_file")
        api.mock(url: url, data: Data("some sound".utf8))
        useAssignment(.make(id: "7"))
        Submission.make(
            from: .make(assignment_id: "7", attempt: 1, body: "some text", submission_type: .online_text_entry, user_id: "3"),
            in: databaseClient
        )
        submission = .make(
            from: .make(
                assignment_id: "7",
                attachments: [
                    .make(id: "1", contentType: "application/pdf", mime_class: "pdf"),
                    .make(id: "2", contentType: "audio/mp4", url: url, mime_class: "audio")
                ],
                attempt: 2,
                submission_type: .online_upload,
                user_id: "3"
            ),
            in: databaseClient
        )
        testee = makeViewModel()
        drainMainQueue()
        let page = hostSwiftUIController(SpeedGraderPageView(
            userIndexInSubmissionList: 0,
            viewModel: testee,
            landscapeSplitLayoutViewModel: .init(),
            handleRefresh: nil
        ))

        // WHEN
        var field = try focusInFile(on: page)
        testee.didSelectFile(fileId: "2")
        // THEN
        waitUntil(5, shouldFail: true) { files(in: page).isEmpty }
        XCTAssertEqual(testee.recording?.id, "2")
        XCTAssertEqual(field.isFirstResponder, false)

        // WHEN
        testee.didSelectFile(fileId: "1")
        waitUntil(5, shouldFail: true) { files(in: page).count == 1 }
        field = try focusInFile(on: page)
        testee.didSelectAttempt(attemptNumber: 1)
        // THEN
        waitUntil(5, shouldFail: true) { files(in: page).isEmpty }
        XCTAssertEqual(testee.selectedAttempt.type, .online_text_entry)
        XCTAssertEqual(field.isFirstResponder, false)
    }

    // MARK: - didSelectAttempt

    func test_didSelectAttempt_shouldSignalSubViewModels() {
        testee = makeViewModel()

        testee.didSelectAttempt(attemptNumber: 42)

        XCTAssertEqual(submissionWordCountInteractor.getWordCountInput?.attempt, 42)
        XCTAssertEqual(gradeStatusInteractorMock.observeGradeStatusChangesInput?.attempt, 42)
    }

    // MARK: - Grade saving forwarding

    func test_gradeSavingStatePublisher_shouldBeGradeViewModelPublisher() {
        let testee = makeViewModel()

        XCTAssertTrue(testee.gradeSavingStatePublisher === testee.gradeViewModel.gradeSavingState)
    }

    // MARK: - Private helpers

    /// The two of `setUp` have no numbers and no names, so the store cannot save anything beside them.
    private func useAssignment(_ item: APIAssignment) {
        databaseClient.delete([assignment!])
        databaseClient.delete([submission!])
        assignment = .make(from: item, in: databaseClient)
    }

    private func files(in controller: UIViewController) -> [FileDetailsViewController] {
        controller.children.flatMap { child in
            (child as? FileDetailsViewController).map { [$0] } ?? files(in: child)
        }
    }

    private func focusInFile(on page: UIViewController) throws -> UITextField {
        waitUntil(5, shouldFail: true) { files(in: page).first?.viewIfLoaded?.window != nil }
        let file = try XCTUnwrap(files(in: page).first)
        let field = UITextField()
        file.view.addSubview(field)
        XCTAssertEqual(field.becomeFirstResponder(), true)
        return field
    }

    private func makeLivePage() -> SpeedGraderPageViewModel {
        SpeedGraderAssembly.makePageViewModel(
            context: .course("1"),
            assignment: assignment,
            submission: submission,
            gradingScheme: nil,
            contextColor: Publishers.typedEmpty(),
            gradeStatusInteractor: gradeStatusInteractorMock,
            submissionWordCountInteractor: submissionWordCountInteractor,
            customGradebookColumnsInteractor: customGradebookColumnsInteractor,
            shownUserID: shownUserID.eraseToAnyPublisher(),
            env: environment
        )
    }

    private func makeViewModel(
        contextColor: AnyPublisher<Color, Never> = Publishers.typedEmpty(),
        gradeInteractor: GradeInteractor = GradeInteractorMock(),
        sayGradeOnOtherPage: @escaping (String, Error) -> Void = { _, _ in },
        sayOnOtherPage: @escaping (String, Error) -> Void = { _, _ in }
    ) -> SpeedGraderPageViewModel {
        .init(
            assignment: assignment,
            latestSubmission: submission,
            contextColor: contextColor,
            gradeViewModel: .init(
                assignment: assignment,
                submission: submission,
                gradeInteractor: gradeInteractor,
                sayOnOtherPage: sayGradeOnOtherPage
            ),
            gradeStatusViewModel: .init(
                userId: submission.userID,
                submissionId: submission.id,
                attempt: submission.attempt,
                interactor: gradeStatusInteractorMock,
                scheduler: .immediate
            ),
            commentListViewModel: .init(
                assignment: assignment,
                latestSubmission: submission,
                latestAttemptNumber: submission.attempt,
                currentUserId: "",
                contextColor: contextColor,
                interactor: SubmissionCommentsInteractorMock(),
                env: environment
            ),
            rubricsViewModel: .init(
                assignment: assignment,
                submission: submission,
                interactor: rubricGradingInteractor,
                router: environment.router,
                sayOnOtherPage: sayOnOtherPage
            ),
            submissionWordCountViewModel: .init(
                userId: submission.userID,
                attempt: submission.attempt,
                interactor: submissionWordCountInteractor,
                scheduler: .immediate
            ),
            studentNotesViewModel: .init(
                userId: submission.userID,
                interactor: customGradebookColumnsInteractor,
                scheduler: .immediate
            ),
            fileSharer: .init(env: environment),
            recordingPlayer: .init { _ in SoundMock() },
            shownUserID: shownUserID.eraseToAnyPublisher()
        )
    }
}
