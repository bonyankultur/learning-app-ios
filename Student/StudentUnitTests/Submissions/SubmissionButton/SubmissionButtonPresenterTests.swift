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

import CoreData
import XCTest
@testable import Student
@testable import Core
import SafariServices
import TestsFoundation

class SubmissionButtonPresenterTests: StudentTestCase {
    class View: UIViewController, SubmissionButtonViewProtocol {
        var resultingError: NSError?
        func showError(_ error: Error) {
            resultingError = error as NSError
        }

        var didChooseMediaRecordingType = false
        func chooseMediaRecordingType() {
            didChooseMediaRecordingType = true
        }
    }

    lazy var button = UIView()
    lazy var presenter = SubmissionButtonPresenter(env: env, view: view, assignmentID: "1")
    lazy var filePicker: FilePickerViewController = {
        let picker = FilePickerViewController.create(env: env, batchID: presenter.batchID)
        picker.loadViewIfNeeded()
        return picker
    }()
    lazy var view = View()

    override func setUp() {
        super.setUp()
        presenter.assignment = Assignment.make(from: .make(submission: .make()))
        presenter.arcID = .none
    }

    func testButtonText() {
        let a = Assignment.make(from: .make(
            submission: .make(submitted_at: nil, workflow_state: .unsubmitted),
            submission_types: [ .online_upload ]
        ))
        let c = Course.make(from: .make(enrollments: [ .make(type: "observer") ]))
        XCTAssertNil(presenter.buttonKind(course: c, assignment: a, quiz: nil, onlineUpload: nil))

        c.enrollments?.first?.type = "student"
        c.enrollments?.first?.role = "SomethingCustom"
        XCTAssertEqual(presenter.buttonKind(course: c, assignment: a, quiz: nil, onlineUpload: nil)?.title, "Submit Assignment")

        a.submission?.submittedAt = Date()
        XCTAssertEqual(presenter.buttonKind(course: c, assignment: a, quiz: nil, onlineUpload: nil)?.title, "Resubmit Assignment")

        a.submission?.workflowState = .graded
        a.submission?.submittedAt = nil
        XCTAssertEqual(presenter.buttonKind(course: c, assignment: a, quiz: nil, onlineUpload: nil)?.title, "Submit Assignment")

        a.submissionTypes = [ .discussion_topic ]
        XCTAssertEqual(presenter.buttonKind(course: c, assignment: a, quiz: nil, onlineUpload: nil)?.title, "View Discussion")

        a.submissionTypes = [ .external_tool ]
        a.isQuizLTI = true
        XCTAssertEqual(presenter.buttonKind(course: c, assignment: a, quiz: nil, onlineUpload: nil)?.title, "Open the Quiz")
        a.isQuizLTI = false
        XCTAssertEqual(presenter.buttonKind(course: c, assignment: a, quiz: nil, onlineUpload: nil)?.title, "Launch External Tool")

        presenter.arcID = .pending
        a.submissionTypes = [.online_upload]
        XCTAssertNil(presenter.buttonKind(course: c, assignment: a, quiz: nil, onlineUpload: nil))

        presenter.arcID = .none
        a.submissionTypes = [ .online_quiz ]
        let quiz = Quiz.make()
        a.quizID = quiz.id
        quiz.submission = QuizSubmission.make(from: .make(started_at: Date()))
        XCTAssertEqual(presenter.buttonKind(course: c, assignment: a, quiz: quiz, onlineUpload: nil)?.title, "Resume Quiz")
        quiz.submission = QuizSubmission.make(from: .make(attempts_left: 0))
        XCTAssertNil(presenter.buttonKind(course: c, assignment: a, quiz: quiz, onlineUpload: nil))
        quiz.submission = nil
        a.submission?.submittedAt = Date()
        XCTAssertEqual(presenter.buttonKind(course: c, assignment: a, quiz: quiz, onlineUpload: nil)?.title, "Retake Quiz")
        a.submission?.submittedAt = nil
        XCTAssertEqual(presenter.buttonKind(course: c, assignment: a, quiz: quiz, onlineUpload: nil)?.title, "Take Quiz")

        a.submissionTypes = [ .online_upload ]
        a.lockedForUser = true
        XCTAssertNil(presenter.buttonKind(course: c, assignment: a, quiz: nil, onlineUpload: nil))

        a.lockedForUser = false
        a.allowedAttempts = 1
        a.submission = Submission.make(from: .make(attempt: 2))
        XCTAssertNil(presenter.buttonKind(course: c, assignment: a, quiz: nil, onlineUpload: nil))
    }

    func testSubmitAssignment() {
        let a = Assignment.make(from: .make(submission_types: [ .none ]))
        presenter.submitAssignment(a, button: button)
        XCTAssertNil(router.presented)

        a.submissionTypes = [ .online_text_entry ]
        presenter.submitAssignment(a, button: button)
        XCTAssert(router.presented is TextSubmissionViewController)
    }

    func testSubmitAssignmentChoose() {
        let a = Assignment.make(from: .make(submission_types: [ .online_text_entry, .online_url ]))
        presenter.submitAssignment(a, button: button)
        XCTAssert(router.presented is UIAlertController)
    }

    func testSubmitAssignmentChooseArc() {
        let a = Assignment.make(from: .make(submission_types: [ .online_upload ]))
        presenter.arcID = .some("1")
        presenter.submitAssignment(a, button: button)
        let alert = router.presented as? UIAlertController
        XCTAssertNotNil(alert)
        XCTAssertEqual(alert?.actions.count, 3)
    }

    func testSubmitTypeMissingSubmission() {
        let a = Assignment.make(from: .make(submission: nil))
        presenter.submitType(.online_text_entry, for: a, button: UIView())
        XCTAssertNil(router.presented)
    }

    func testSubmitTypeLTI() {
        let a = Assignment.make(from: .make(
            discussion_topic: .make(html_url: URL(string: "/discussion")),
            external_tool_tag_attributes: .init(content_id: "1")
        ))
        presenter.submitType(.external_tool, for: a, button: UIView())
        XCTAssertNil(router.presented)

        let request = GetSessionlessLaunchURLRequest(
            context: .course("1"),
            id: "1",
            url: nil,
            assignmentID: "1",
            moduleItemID: nil,
            launchType: .assessment,
            resourceLinkLookupUUID: nil
        )
        api.mock(request, value: .make(url: URL(string: "https://instructure.com")!))
        presenter.submitType(.external_tool, for: a, button: UIView())
        wait(for: [router.showExpectation], timeout: 5)
        XCTAssert(router.presented is SFSafariViewController)
    }

    func testSubmitTypeDiscussion() {
        let url = URL(string: "/discussion")!
        let a = Assignment.make(from: .make(discussion_topic: .make()))
        presenter.submitType(.discussion_topic, for: a, button: UIView())
        XCTAssert(router.calls.isEmpty)

        a.discussionTopic?.htmlURL = url
        presenter.submitType(.discussion_topic, for: a, button: UIView())
        XCTAssert(router.lastRoutedTo(URL(string: "/discussion")!))
    }

    func testSubmitTypeMedia() {
        let a = Assignment.make()
        presenter.submitType(.media_recording, for: a, button: UIView())
        let nav = router.presented as? UINavigationController
        XCTAssertNotNil(nav)
        XCTAssertNotNil(nav?.viewControllers.first as? FilePickerViewController)
    }

    func testSubmitTypeText() {
        let a = Assignment.make()
        presenter.submitType(.online_text_entry, for: a, button: UIView())
        XCTAssert(router.presented is TextSubmissionViewController)
    }

    func testSubmitTypeQuiz() {
        let a = Assignment.make()
        presenter.submitType(.online_quiz, for: a, button: UIView())
        XCTAssert(router.calls.isEmpty)
        a.quizID = "1"
        presenter.submitType(.online_quiz, for: a, button: UIView())
        XCTAssert(router.presented is StudentQuizWebViewController)
    }

    func testSubmitTypeUpload() {
        let a = Assignment.make()
        presenter.submitType(.online_upload, for: a, button: UIView())
        let nav = router.presented as? UINavigationController
        XCTAssertNotNil(nav)
        XCTAssertNotNil(nav?.viewControllers.first as? FilePickerViewController)
    }

    func testSubmitTypeURL() {
        let a = Assignment.make()
        presenter.submitType(.online_url, for: a, button: UIView())
        XCTAssert(router.presented is UrlSubmissionViewController)
    }

    func testSubmitArc() {
        let a = Assignment.make()
        presenter.arcID = .some("4")
        presenter.submitArc(assignment: a)
        let nav = router.presented as? UINavigationController
        XCTAssertNotNil(nav)
        XCTAssertNotNil(nav?.viewControllers.first as? ArcSubmissionViewController)
    }

    func testSubmitTypeBad() {
        let a = Assignment.make()
        presenter.submitType(.on_paper, for: a, button: UIView())
        XCTAssertNil(router.presented)
    }

    func testPickFilesEmptyExtensions() {
        let a = Assignment.make(from: .make(allowed_extensions: [], submission_types: [ .online_upload ]))
        presenter.pickFiles(for: a, selectedSubmissionTypes: [.online_upload])
        let filePicker = (router.presented as? UINavigationController)?.viewControllers.first as? FilePickerViewController
        XCTAssertEqual(filePicker?.sources, [.files, .library, .camera, .documentScan])
    }

    func testPickFilesFilesOnly() {
        let a = Assignment.make(from: .make(allowed_extensions: [ "txt" ], submission_types: [ .online_upload ]))
        presenter.pickFiles(for: a, selectedSubmissionTypes: [ .online_upload ])
        let filePicker = (router.presented as? UINavigationController)?.viewControllers.first as? FilePickerViewController
        XCTAssertEqual(filePicker?.sources, [.files])
    }

    func testPickFilesImages() {
        let a = Assignment.make(from: .make(allowed_extensions: [ "jpg" ], submission_types: [ .online_upload ]))
        presenter.pickFiles(for: a, selectedSubmissionTypes: [ .online_upload ])
        let filePicker = (router.presented as? UINavigationController)?.viewControllers.first as? FilePickerViewController
        XCTAssertEqual(filePicker?.sources, [.files, .library, .camera, .documentScan])
    }

    func test_pickFiles_whenOnlySoundIsAllowed_shouldStartWithTheRecorder() {
        let a = Assignment.make(from: .make(allowed_extensions: [ "m4a", "mp3", "aac", "wav" ], name: "some name", submission_types: [ .online_upload ]))
        presenter.pickFiles(for: a, selectedSubmissionTypes: [ .online_upload ])
        let filePicker = (router.presented as? UINavigationController)?.viewControllers.first as? FilePickerViewController
        XCTAssertEqual(filePicker?.sources, [.files, .audio])
        XCTAssertEqual(filePicker?.startsWithRecorder, true)
        XCTAssertEqual(filePicker?.canChooseOtherFile, false)
        XCTAssertEqual(filePicker?.maxFileCount, 1)
        XCTAssertEqual(filePicker?.recordingName, "some name")
    }

    func test_pickFiles_whenSoundIsOneOfTheAllowedTypes_shouldOfferTheRecorder() {
        let a = Assignment.make(from: .make(allowed_extensions: [ "txt", "m4a" ], submission_types: [ .online_upload ]))
        presenter.pickFiles(for: a, selectedSubmissionTypes: [ .online_upload ])
        let filePicker = (router.presented as? UINavigationController)?.viewControllers.first as? FilePickerViewController
        XCTAssertEqual(filePicker?.sources, [.files, .audio])
        XCTAssertEqual(filePicker?.startsWithRecorder, false)
        XCTAssertEqual(filePicker?.canChooseOtherFile, true)
        XCTAssertEqual(filePicker?.maxFileCount, .max)
    }

    func test_pickFiles_shouldOfferOnlyWaysToAFileThatIsTaken() {
        XCTAssertEqual(sources(allowedExtensions: ["pdf", "docx"]), [.files, .documentScan])
        XCTAssertEqual(sources(allowedExtensions: ["png"]), [.files, .library, .camera, .documentScan])
        // The camera saves a film as mov, and the recorder saves sound as m4a.
        XCTAssertEqual(sources(allowedExtensions: ["mp4"]), [.files, .library])
        XCTAssertEqual(sources(allowedExtensions: ["mp3"]), [.files])
    }

    func test_pickFiles_whenOnlyAnotherKindOfSoundIsAllowed_shouldNotStartWithTheRecorder() {
        let filePicker = pickFiles(allowedExtensions: ["mp3"])

        XCTAssertEqual(filePicker?.startsWithRecorder, false)
        XCTAssertEqual(filePicker?.canChooseOtherFile, true)
    }

    func test_askForKindsOfFiles_whenTheTeacherHasAddedAKind_shouldOfferItsWays() {
        let filePicker = pickFiles(allowedExtensions: ["pdf"])
        XCTAssertEqual(filePicker?.sources, [.files, .documentScan])
        api.mock(
            GetAssignment(courseID: "1", assignmentID: "1", include: [.submission]),
            value: .make(allowed_extensions: ["pdf", "jpg"], submission_types: [.online_upload])
        )
        var isAnswered = false

        filePicker?.askForKindsOfFiles? { isAnswered = true }

        waitUntil(5, shouldFail: true) { isAnswered }
        XCTAssertEqual(filePicker?.sources, [.files, .library, .camera, .documentScan])
        XCTAssertEqual(filePicker?.utis.contains { $0.isImage }, true)
    }

    func test_askForKindsOfFiles_whenTheServerDoesNotAnswer_shouldChangeNothingAndSayNothing() {
        let filePicker = pickFiles(allowedExtensions: ["pdf"])
        let utis = filePicker?.utis
        let shownPages = router.viewControllerCalls.count
        api.mock(GetAssignment(courseID: "1", assignmentID: "1", include: [.submission]), error: NSError.internalError())
        var isAnswered = false

        filePicker?.askForKindsOfFiles? { isAnswered = true }

        waitUntil(5, shouldFail: true) { isAnswered }
        XCTAssertEqual(filePicker?.sources, [.files, .documentScan])
        XCTAssertEqual(filePicker?.utis, utis)
        XCTAssertEqual(filePicker?.allowedExtensions(), ["pdf"])
        XCTAssertEqual(router.viewControllerCalls.count, shownPages)
    }

    /// The app writes the answer in the background, and the page reads another context. The new kinds must be there when the answer comes.
    func test_askForKindsOfFiles_withTheDatabaseOfTheApp_shouldKnowTheNewKindsInTheAnswer() throws {
        let container = NSPersistentContainer.create(appGroup: nil, session: .make(userID: Foundation.UUID().uuidString))
        addTeardownBlock { container.destroy() }
        env.database = container
        let assignment = Assignment.make(
            from: .make(allowed_extensions: ["pdf"], submission_types: [.online_upload]),
            in: container.viewContext
        )
        presenter.pickFiles(for: assignment, selectedSubmissionTypes: [.online_upload])
        let nav = try XCTUnwrap(router.presented as? UINavigationController)
        let filePicker = try XCTUnwrap(nav.viewControllers.first as? FilePickerViewController)

        // More than one time, because a wrong order would not show each time.
        for number in 1...20 {
            let takesPictures = number % 2 == 1
            api.mock(
                GetAssignment(courseID: "1", assignmentID: "1", include: [.submission]),
                value: .make(allowed_extensions: takesPictures ? ["pdf", "jpg"] : ["pdf"], submission_types: [.online_upload])
            )
            var sourcesInAnswer: [FilePickerSource]?

            filePicker.askForKindsOfFiles? { sourcesInAnswer = filePicker.sources }

            waitUntil(5, shouldFail: true) { sourcesInAnswer != nil }
            XCTAssertEqual(sourcesInAnswer, takesPictures ? [.files, .library, .camera, .documentScan] : [.files, .documentScan], "\(number)")
        }
    }

    private func sources(allowedExtensions: [String]) -> [FilePickerSource]? {
        pickFiles(allowedExtensions: allowedExtensions)?.sources
    }

    private func pickFiles(allowedExtensions: [String]) -> FilePickerViewController? {
        // `make` would add a second assignment with the ID of the one from `setUp`, and an answer of the server could go to the wrong one.
        let assignment = Assignment.save(
            .make(allowed_extensions: allowedExtensions, submission_types: [.online_upload]),
            in: databaseClient,
            updateSubmission: false,
            updateScoreStatistics: false
        )
        try? databaseClient.save()
        presenter.pickFiles(for: assignment, selectedSubmissionTypes: [.online_upload])
        return (router.presented as? UINavigationController)?.viewControllers.first as? FilePickerViewController
    }

    func test_submitType_whenNightlyDownloadIsRunning_shouldOpenNoPage() throws {
        let assignment = try XCTUnwrap(presenter.assignment)
        env.userDidLogin(session: currentSession)
        env.userDidLogin(session: .make(userID: "some other id"), isSilent: true)

        for type in [SubmissionType.online_upload, .online_text_entry, .online_url, .media_recording, .online_quiz, .external_tool] {
            presenter.submitType(type, for: assignment, button: UIView())
        }
        presenter.arcID = .some("4")
        presenter.submitArc(assignment: assignment)

        XCTAssertNil(router.presented)
        XCTAssertEqual(router.calls.isEmpty, true)
        XCTAssertEqual(view.snackBarOnScreen().visibleSnack, "This is not possible right now. Try again in a while.")
    }

    func testPickMediaRecordings() {
        let a = Assignment.make(from: .make(allowed_extensions: [], submission_types: [ .online_upload, .media_recording ]))
        presenter.pickFiles(for: a, selectedSubmissionTypes: [ .media_recording ])
        let filePicker = (router.presented as? UINavigationController)?.viewControllers.first as? FilePickerViewController
        XCTAssertEqual(filePicker?.sources, [.files, .library, .camera, .audio])
    }

    func test_submit_whenItIsMediaRecording_shouldNotLeaveWaitingWork() throws {
        let assignment = Assignment.make(from: .make(submission: .make(), submission_types: [ .media_recording ]))
        presenter.pickFiles(for: assignment, selectedSubmissionTypes: [ .media_recording ])
        let filePicker = try XCTUnwrap((router.presented as? UINavigationController)?.viewControllers.first as? FilePickerViewController)
        filePicker.loadViewIfNeeded()
        let url = URL.Directories.temporary.appendingPathComponent("SubmissionButtonPresenterTests.m4a")
        try "some sound".write(to: url, atomically: true, encoding: .utf8)
        let file = try uploadManager.add(url: url, batchID: filePicker.batchID)
        filePicker.files.refresh()

        presenter.submit(filePicker)

        XCTAssertEqual(filePicker.files.count, 1)
        XCTAssertEqual(file.context, nil)
        // Only the files. A draft that another test has left on the disk says nothing about this one.
        XCTAssertEqual(uploadManager.hasUnsentWork(of: currentSession), false)
    }

    func test_retry_whenAllFilesAreOnTheServer_shouldAskBeforeItSendsAgain() throws {
        let url = URL.Directories.temporary.appendingPathComponent("SubmissionButtonPresenterTests-retry.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        let file = try uploadManager.add(url: url, batchID: presenter.batchID)
        file.context = .submission(courseID: "1", assignmentID: "1", comment: nil, attempt: 1)
        file.id = "7"
        file.uploadError = "some error"
        try databaseClient.save()
        filePicker.files.refresh()
        let request = GetAssignmentRequest(courseID: "1", assignmentID: "1", include: [.submission])

        // WHEN nobody knows if the server has it
        api.mock(request, error: NSError.internalError())
        presenter.retry(filePicker)
        drainMainQueue()
        // THEN
        XCTAssertEqual(uploadManager.uploadWasCalled, false)
        XCTAssertEqual(filePicker.files.count, 1)

        // WHEN the server has another one, and the file is gone there
        api.mock(request, value: .make(submission: .make(attachments: [.make(id: "8")])))
        api.mock(GetFileRequest(context: nil, fileID: "7", include: []), error: NSError.internalError())
        presenter.retry(filePicker)
        // THEN
        waitUntil(5, shouldFail: true) { uploadManager.uploadWasCalled }
        XCTAssertEqual(file.id, nil)

        // WHEN the server has it
        file.id = "7"
        try databaseClient.save()
        uploadManager.uploadWasCalled = false
        api.mock(request, value: .make(submission: .make(attachments: [.make(id: "7")])))
        presenter.retry(filePicker)
        waitUntil(5, shouldFail: true) { filePicker.files.isEmpty }
        // THEN
        XCTAssertEqual(uploadManager.uploadWasCalled, false)
        XCTAssertEqual(router.dismissed, filePicker)
    }

    func test_retry_whenServerStillHasTheFile_shouldHandItInWithoutAnotherUpload() throws {
        let url = URL.Directories.temporary.appendingPathComponent("SubmissionButtonPresenterTests-refused.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        let file = try uploadManager.add(url: url, batchID: presenter.batchID)
        file.context = .submission(courseID: "1", assignmentID: "1", comment: nil, attempt: 1)
        file.id = "7"
        file.uploadError = "some error"
        try databaseClient.save()
        filePicker.files.refresh()
        api.mock(GetAssignmentRequest(courseID: "1", assignmentID: "1", include: [.submission]), value: .make(submission: nil))
        var isHandedIn = false
        let submission = CreateSubmissionRequest.Body.Submission(
            text_comment: nil,
            group_comment: nil,
            submission_type: .online_upload,
            file_ids: ["7"]
        )
        api.mock(CreateSubmissionRequest(context: .course("1"), assignmentID: "1", body: .init(submission: submission))) { _ in
            isHandedIn = true
            return (.make(), nil, nil)
        }

        // WHEN another account opens during the question
        let question = api.mock(GetFileRequest(context: nil, fileID: "7", include: []), value: .make(id: "7"))
        question.suspend()
        presenter.retry(filePicker)
        waitUntil(5, shouldFail: true) { question.queue.count == 1 }
        env.currentSession = .make(userID: "some other id")
        question.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(isHandedIn, false)
        XCTAssertEqual(uploadManager.uploadWasCalled, false)

        // WHEN
        env.currentSession = currentSession
        presenter.retry(filePicker)
        // THEN
        waitUntil(10, shouldFail: true) { isHandedIn }
        XCTAssertEqual(uploadManager.uploadWasCalled, false)
    }

    func test_retry_whenOneOfTwoFilesWasRefused_shouldUploadOnlyThatOne() throws {
        let files = try ["name 1.txt", "name 2.txt"].map { name in
            let url = URL.Directories.temporary.appendingPathComponent(name)
            try "some text".write(to: url, atomically: true, encoding: .utf8)
            let file = try uploadManager.add(url: url, batchID: presenter.batchID)
            file.context = .submission(courseID: "1", assignmentID: "1", comment: nil, attempt: 1)
            return file
        }
        files[0].id = "7"
        files[1].uploadError = "some error"
        try databaseClient.save()
        filePicker.files.refresh()
        api.mock(GetFileRequest(context: nil, fileID: "7", include: []), value: .make(id: "7"))

        // WHEN
        presenter.retry(filePicker)
        waitUntil(5, shouldFail: true) { uploadManager.uploadWasCalled }
        // THEN
        XCTAssertEqual(uploadManager.uploadedFileNames, [files[1].filename])
        XCTAssertEqual(files[0].id, "7")

        // WHEN the person takes the refused file away, chooses another one, and presses "Submit"
        uploadManager.uploadedFileNames = []
        files[1].uploadError = nil
        try databaseClient.save()
        presenter.submit(filePicker)
        waitUntil(5, shouldFail: true) { !uploadManager.uploadedFileNames.isEmpty }
        // THEN
        XCTAssertEqual(uploadManager.uploadedFileNames, [files[1].filename])

        // WHEN the server has lost the first one
        uploadManager.uploadedFileNames = []
        api.mock(GetFileRequest(context: nil, fileID: "7", include: []), error: NSError.internalError())
        presenter.retry(filePicker)
        waitUntil(5, shouldFail: true) { !uploadManager.uploadedFileNames.isEmpty }
        // THEN
        XCTAssertEqual(Set(uploadManager.uploadedFileNames), Set(files.map(\.filename)))
    }

    func test_retry_whenPressedTwice_shouldAskTheServerOnce() throws {
        let url = URL.Directories.temporary.appendingPathComponent("SubmissionButtonPresenterTests-twice.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        let file = try uploadManager.add(url: url, batchID: presenter.batchID)
        file.context = .submission(courseID: "1", assignmentID: "1", comment: nil, attempt: 1)
        file.id = "7"
        file.uploadError = "some error"
        try databaseClient.save()
        filePicker.files.refresh()
        let question = api.mock(GetAssignmentRequest(courseID: "1", assignmentID: "1", include: [.submission]), error: NSError.internalError())
        question.suspend()

        // WHEN
        presenter.retry(filePicker)
        presenter.retry(filePicker)
        presenter.submit(filePicker)
        drainMainQueue()
        // THEN
        XCTAssertEqual(question.queue.count, 1)
        XCTAssertEqual(uploadManager.uploadWasCalled, false)

        // WHEN the answer has come
        question.resume()
        drainMainQueue()
        question.suspend()
        presenter.retry(filePicker)
        // THEN the button works again
        waitUntil(5, shouldFail: true) { question.queue.count == 1 }
    }

    func test_submit_whenAFileWaitsForAnotherOne_shouldUploadOnlyTheNewOne() throws {
        let files = try ["name 1.txt", "name 2.txt"].map { name in
            let url = URL.Directories.temporary.appendingPathComponent(name)
            try "some text".write(to: url, atomically: true, encoding: .utf8)
            return try uploadManager.add(url: url, batchID: presenter.batchID)
        }
        // It was in a try before, and the other file of that try is deleted
        files[0].id = "7"
        try databaseClient.save()
        filePicker.files.refresh()
        api.mock(GetFileRequest(context: nil, fileID: "7", include: []), value: .make(id: "7"))

        presenter.submit(filePicker)
        waitUntil(5, shouldFail: true) { uploadManager.uploadWasCalled }

        XCTAssertEqual(uploadManager.uploadedFileNames, [files[1].filename])
        XCTAssertEqual(files[0].id, "7")
    }

    func testRetryFileUpload() {
        XCTAssertNoThrow(presenter.retry(filePicker))
    }

    func test_submit_whenAnotherAccountIsOpen_shouldNotSendItsFiles() throws {
        let url = URL.Directories.temporary.appendingPathComponent("SubmissionButtonPresenterTests-other-account.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        _ = try uploadManager.add(url: url, batchID: presenter.batchID)
        filePicker.files.refresh()
        let session = env.currentSession

        // WHEN
        env.currentSession = .make(userID: "some other id")
        presenter.submit(filePicker)
        // THEN
        XCTAssertEqual(uploadManager.uploadWasCalled, false)
        XCTAssertEqual(filePicker.snackBarOnScreen().visibleSnack, "This is not possible right now. Try again in a while.")
        XCTAssertEqual(filePicker.files.count, 1)

        // WHEN
        env.currentSession = session
        presenter.submit(filePicker)
        // THEN
        XCTAssertEqual(uploadManager.uploadWasCalled, true)
    }

    func test_cancel_shouldDeleteOnlyTheFilesOfThePage() throws {
        let url = URL.Directories.temporary.appendingPathComponent("SubmissionButtonPresenterTests-cancel.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        let session = env.currentSession
        XCTAssertEqual(filePicker.files.count, 0)
        env.currentSession = .make(userID: "some other id")
        let otherFile = try uploadManager.add(url: url, batchID: presenter.batchID)

        // WHEN the page has no file
        presenter.cancel(filePicker)
        // THEN
        XCTAssertEqual(uploadManager.cancelWasCalled, false)
        XCTAssertEqual(databaseClient.fetch() as [File], [otherFile])

        // WHEN it has one
        env.currentSession = session
        _ = try uploadManager.add(url: url, batchID: presenter.batchID)
        filePicker.files.refresh()
        XCTAssertEqual(filePicker.files.count, 1)
        presenter.cancel(filePicker)
        // THEN
        waitUntil(5, shouldFail: true) { (databaseClient.fetch() as [File]) == [otherFile] }
    }

    func testCanSubmitFilePicker() throws {
        XCTAssertFalse(presenter.canSubmit(filePicker))
        let url = URL.Directories.temporary.appendingPathComponent("SubmissionButtonPresenterTests-submit-files.txt")
        FileManager.default.createFile(atPath: url.path, contents: "test".data(using: .utf8), attributes: nil)
        try UploadManager.shared.add(url: url, batchID: presenter.batchID)
        let filePicker = FilePickerViewController.create(env: env, batchID: presenter.batchID)
        XCTAssertTrue(presenter.canSubmit(filePicker))
    }
}
