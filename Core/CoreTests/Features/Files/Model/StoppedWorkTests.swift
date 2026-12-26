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

@testable import Core
import CoreData
import TestsFoundation
import XCTest

final class StoppedWorkTests: CoreTestCase {

    private static let testData = (
        createdAt: Date.make(year: 2025, month: 9, day: 15),
        before: Date.make(year: 2025, month: 9, day: 10),
        after: Date.make(year: 2025, month: 9, day: 20)
    )
    private lazy var testData = Self.testData

    /// The system runs the block on another thread, and it must be so here: the renewal of the token needs the main thread.
    private struct BackgroundProcess: ProcessManager {
        func performExpiringActivity(reason: String, completion: @escaping (Bool) -> Void) {
            DispatchQueue.global().async { completion(false) }
        }
    }

    // MARK: - Text of a failed file

    func test_failureText_shouldNeverBeTheTextOfTheServer() {
        let handIn = FileUploadContext.submission(courseID: "1", assignmentID: "2", comment: nil)
        let file = File.make()
        file.context = handIn
        file.uploadError = nil
        XCTAssertEqual(file.failureText(in: [file]), nil)

        // WHEN the file did not arrive
        file.id = nil
        file.localFileURL = URL(fileURLWithPath: "/some name.txt")
        file.uploadError = "some text of the server"
        // THEN
        XCTAssertEqual(file.failureText(in: [file]), "The file could not be uploaded. It is still here.")

        // WHEN the server has the file, but not the hand-in
        file.id = "some id"
        // THEN
        XCTAssertEqual(file.failureText(in: [file]), "The submission did not arrive. The file is still here.")

        // WHEN there is another file
        XCTAssertEqual(file.failureText(in: [file, File.make(from: .make(id: "some other id"))]), "The submission did not arrive. The files are still here.")

        // WHEN it is a recording
        file.localFileURL = URL(fileURLWithPath: "/some name.m4a")
        // THEN
        XCTAssertEqual(file.failureText(in: [file]), "The submission did not arrive. The recording is still here.")
        file.id = nil
        XCTAssertEqual(file.failureText(in: [file]), "The recording could not be uploaded. It is still here.")

        // WHEN the app gives the file no number, so that it goes out again
        file.uploadError = file.handInFailureText
        // THEN
        XCTAssertEqual(file.failureText(in: [file]), "The submission did not arrive. The recording is still here.")

        // WHEN the app knows the reason
        for reason in KeptReason.allCases {
            file.uploadError = reason.text
            XCTAssertEqual(file.failureText(in: [file]), reason.text)
        }
    }

    func test_keptFiles_shouldHaveOneWordForPageAndCard() {
        let file = File.make()
        for (name, text) in [
            ("name.m4a", "The recording is still here."),
            ("name.MOV", "The recording is still here."),
            ("name.pdf", "The file is still here."),
            ("name.jpg", "The file is still here.")
        ] {
            file.localFileURL = URL(fileURLWithPath: "/\(name)")
            XCTAssertEqual(KeptFiles([file]).stillHereText, text, name)
            // The copy can be gone, and then only the name is left.
            file.localFileURL = nil
            file.filename = name
            XCTAssertEqual(KeptFiles([file]).stillHereText, text, name)
        }
        XCTAssertEqual(KeptFiles([file, file]).stillHereText, "The files are still here.")
    }

    // MARK: - Decision

    func test_decision_whenNothingIsHandedInSince_shouldBeSend() {
        // WHEN
        var testee = makeWork(attempt: 2)
        // THEN
        XCTAssertEqual(testee.decision(for: .make(submission: nil)), .send)
        XCTAssertEqual(testee.decision(for: makeAssignment(attempt: 1, submittedAt: testData.after)), .send)

        // WHEN the number of the attempt is not known
        testee = makeWork(attempt: nil)
        // THEN
        XCTAssertEqual(testee.decision(for: makeAssignment(attempt: 1, submittedAt: testData.before)), .send)
    }

    func test_decision_whenDueDateHasPassed_shouldBeSend() {
        XCTAssertEqual(makeWork(attempt: 1).decision(for: .make(can_submit: true, due_at: testData.before, submission: nil)), .send)
    }

    func test_decision_whenThereIsNewerSubmission_shouldKeep() {
        XCTAssertEqual(
            makeWork(attempt: 2).decision(for: makeAssignment(attempt: 2, submittedAt: testData.after)),
            .keep(.newerSubmission)
        )
        XCTAssertEqual(
            makeWork(attempt: nil).decision(for: makeAssignment(attempt: 2, submittedAt: testData.after)),
            .keep(.newerSubmission)
        )
    }

    func test_decision_whenAssignmentIsClosed_shouldKeep() {
        XCTAssertEqual(makeWork(attempt: 1).decision(for: .make(can_submit: false, submission: nil)), .keep(.closedAssignment))
        // also if there is a newer one, because then the person can not send this one too
        let submission = APISubmission.make(attempt: 2, submitted_at: testData.after)
        XCTAssertEqual(makeWork(attempt: 2).decision(for: .make(can_submit: false, submission: submission)), .keep(.closedAssignment))
        XCTAssertEqual(makeWork(attempt: 1).decision(for: .make(locked_for_user: true, submission: nil)), .keep(.closedAssignment))
    }

    func test_decision_whenServerHasTheSameFiles_shouldBeArrived() {
        let assignment = makeAssignment(attempt: 2, submittedAt: testData.after, fileIDs: ["1", "2"])

        XCTAssertEqual(makeWork(attempt: 2, fileIDs: ["1", "2"]).decision(for: assignment), .hasArrived)
        XCTAssertEqual(makeWork(attempt: 2, fileIDs: ["1"]).decision(for: assignment), .keep(.newerSubmission))
        XCTAssertEqual(makeWork(attempt: 2, fileIDs: nil).decision(for: assignment), .keep(.newerSubmission))
    }

    // MARK: - From the refusal to the hand-in

    func test_handIn_whenLoginHasEndedInTheBackground_shouldGoOutOnceAfterTheNextLogin() throws {
        let personOnScreen = LoginSession.make(accessToken: "token 1", userID: "id 1")
        let owner = LoginSession.make(
            accessToken: "old token",
            refreshToken: "old refresh token",
            userID: "id 2",
            clientID: "client id",
            clientSecret: "client secret"
        )
        let ownerAfterLogin = LoginSession.make(accessToken: "new token", refreshToken: "new refresh token", userID: "id 2")
        LoginSession.clearAll()
        LoginSession.add(personOnScreen)
        LoginSession.add(owner)
        show(personOnScreen)
        let manager = makeManager()
        environment.uploadManager = manager
        try addUploadedFile(of: owner)
        let handInTokens = mockServer(refreshToken: "old refresh token")

        // WHEN the upload ends, and the login of the owner has ended
        endUpload(taskID: "some task", in: manager)
        waitUntil(10, shouldFail: true) { files.first?.uploadError != nil }
        // THEN nobody is asked, nothing is handed in and nothing is lost
        XCTAssertNil(router.presented)
        XCTAssertEqual(handInTokens(), [])
        XCTAssertEqual(LoginSession.sessions.contains(owner), true)
        XCTAssertEqual(environment.currentSession, personOnScreen)
        XCTAssertEqual(manager.stoppedWork(of: owner).map(\.batchID), ["assignment-2"])
        XCTAssertEqual(manager.stoppedWork(of: personOnScreen), [])

        // WHEN the person on the screen starts the app again
        StoppedWorkSender(env: environment).send()
        drainMainQueue()
        // THEN
        XCTAssertEqual(handInTokens(), [])

        // WHEN the owner logs in, and the start runs twice
        LoginSession.add(ownerAfterLogin)
        show(ownerAfterLogin)
        StoppedWorkSender(env: environment).send()
        StoppedWorkSender(env: environment).send()
        waitUntil(10, shouldFail: true) { files.isEmpty }
        // THEN
        XCTAssertEqual(handInTokens(), ["Bearer new token"])
        XCTAssertEqual(manager.stoppedWork(of: ownerAfterLogin), [])
    }

    func test_claim_shouldSucceedOnce() throws {
        try addUploadedFile(of: currentSession)
        files.forEach { UnsentWorkFolder.shared.setStoppedByLogin(true, for: $0) }
        let work = try XCTUnwrap(uploadManager.stoppedWork(of: currentSession).first)

        XCTAssertEqual(uploadManager.claim(work, of: currentSession), true)
        XCTAssertEqual(uploadManager.claim(work, of: currentSession), false)
        XCTAssertEqual(uploadManager.stoppedWork(of: currentSession), [])
    }

    func test_send_whenServerDoesNotAnswer_shouldTryAgainAtTheNextStart() throws {
        try addUploadedFile(of: currentSession)
        files.forEach { UnsentWorkFolder.shared.setStoppedByLogin(true, for: $0) }
        api.mock(GetAssignmentRequest(courseID: "1", assignmentID: "2", include: [.submission]), error: NSError.internalError())

        StoppedWorkSender(env: environment).send()
        drainMainQueue()

        XCTAssertEqual(uploadManager.stoppedWork(of: currentSession).count, 1)
    }

    func test_send_whenThereIsNewerSubmission_shouldKeepItAndSayWhy() throws {
        try addUploadedFile(of: currentSession)
        files.forEach { UnsentWorkFolder.shared.setStoppedByLogin(true, for: $0) }
        api.mock(
            GetAssignmentRequest(courseID: "1", assignmentID: "2", include: [.submission]),
            value: makeAssignment(attempt: 3, submittedAt: testData.after)
        )

        StoppedWorkSender(env: environment).send()
        waitUntil(10, shouldFail: true) { files.first?.uploadError != nil }

        XCTAssertEqual(files.first?.uploadError, "There is a newer submission for this assignment.")
        XCTAssertEqual(uploadManager.stoppedWork(of: currentSession), [])
    }

    // MARK: - One time only

    func test_handIn_whenItIsOnItsWay_shouldNotGoOutAgainAndNotBeDeleted() throws {
        let manager = makeManager()
        try addUploadedFile(of: currentSession, taskID: nil, uploadError: "some error")
        let handIn = api.mock(makeHandInRequest(), value: .make())
        handIn.suspend()
        let address = api.mock(PostFileUploadTargetRequest(
            context: handInContext,
            body: .init(name: "name.txt", on_duplicate: .rename, parent_folder_path: nil, size: 42)
        ))
        address.suspend()

        // WHEN the app sends the work by itself
        manager.retry(batchID: "assignment-2")
        waitUntil(10, shouldFail: true) { handIn.queue.count == 1 }
        // THEN
        XCTAssertEqual(files.map(\.isUploading), [true])
        XCTAssertEqual(files.map(\.uploadError), [nil])

        // WHEN the person sends it too, or deletes it
        manager.upload(batch: "assignment-2", to: handInContext)
        manager.retry(batchID: "assignment-2")
        manager.cancel(batchID: "assignment-2")
        drainMainQueue()
        // THEN
        XCTAssertEqual(address.queue.count, 0)
        XCTAssertEqual(handIn.queue.count, 1)
        XCTAssertEqual(files.count, 1)

        // WHEN
        handIn.resume()
        // THEN
        waitUntil(10, shouldFail: true) { files.isEmpty }
    }

    func test_handIn_whenAllUploadsEndTogether_shouldGoOutOnce() throws {
        let manager = makeManager()
        try addUploadedFile(of: currentSession, id: "5", taskID: "task 1")
        try addUploadedFile(of: currentSession, id: "6", taskID: "task 2")
        let handIn = api.mock(makeHandInRequest(), value: .make())
        handIn.suspend()

        endUpload(taskID: "task 1", in: manager)
        waitUntil(10, shouldFail: true) { handIn.queue.count == 1 }
        endUpload(taskID: "task 2", in: manager)
        RunLoop.current.run(until: Date() + 0.5)

        XCTAssertEqual(handIn.queue.count, 1)
        handIn.resume()
        waitUntil(10, shouldFail: true) { files.isEmpty }
    }

    func test_handIn_whenServerRefusesIt_shouldNotLookOnItsWay() throws {
        let manager = makeManager()
        try addUploadedFile(of: currentSession, id: "5", taskID: "task 1")
        try addUploadedFile(of: currentSession, id: "6", taskID: "task 2")
        api.mock(makeHandInRequest(), error: NSError.internalError())

        endUpload(taskID: "task 1", in: manager)
        waitUntil(10, shouldFail: true) { files.contains { $0.uploadError != nil } }

        XCTAssertEqual(files.map(\.isUploading), [false, false])
    }

    func test_handIn_whenAccountIsGone_shouldNotLookOnItsWay() throws {
        let manager = makeManager()
        let goneAccount = LoginSession.make(userID: "some other id")
        try addUploadedFile(of: goneAccount, id: "5", taskID: "task 1")
        try addUploadedFile(of: goneAccount, id: "6", taskID: "task 2")

        endUpload(taskID: "task 1", in: manager)
        waitUntil(10, shouldFail: true) { files.contains { $0.uploadError != nil } }

        XCTAssertEqual(files.map(\.isUploading), [false, false])
    }

    func test_findStoppedUploads_whenSystemHasStoppedTheUpload_shouldNotLookOnItsWay() throws {
        let manager = makeManager()
        try addUploadedFile(of: currentSession, id: nil, taskID: "task of a closed app")

        // WHEN the system still has the upload
        manager.findRunningUploads = { $0(["task of a closed app"]) }
        manager.findStoppedUploads(delay: 0)
        RunLoop.current.run(until: Date() + 0.5)
        // THEN
        XCTAssertEqual(files.map(\.isUploading), [true])
        XCTAssertEqual(files.map(\.uploadError), [nil])

        // WHEN it does not
        manager.findRunningUploads = { $0(["some other task"]) }
        manager.findStoppedUploads(delay: 0)
        waitUntil(10, shouldFail: true) { files.first?.uploadError != nil }
        // THEN
        XCTAssertEqual(files.map(\.isUploading), [false])
        XCTAssertEqual(notificationCenter.requests.last?.content.title, "Not handed in")
    }

    func test_findStoppedUploads_whenWorkMovesOn_shouldChangeNothing() throws {
        let manager = makeManager()
        try addUploadedFile(of: currentSession, taskID: "task 1")

        // WHEN the system tells the end of the upload soon after the start
        manager.findRunningUploads = { $0([]) }
        manager.findStoppedUploads(delay: 0.5)
        let file = try XCTUnwrap(files.first)
        file.taskID = UploadManager.handInTaskID
        try databaseClient.save()
        RunLoop.current.run(until: Date() + 1.5)

        // THEN
        XCTAssertEqual(files.map(\.isUploading), [true])
        XCTAssertEqual(files.map(\.uploadError), [nil])
    }

    func test_findStoppedUploads_whenItIsAComment_shouldShowItWithTheButtonToTryAgain() throws {
        let manager = makeManager()
        try addUploadedFile(of: currentSession, id: "5", taskID: nil, context: commentContext)
        try addUploadedFile(of: currentSession, id: nil, taskID: "task of a closed app", context: commentContext)
        let isPageTold = expectation(forNotification: .unsentCommentsDidChange, object: nil)
        isPageTold.assertForOverFulfill = false

        // WHEN the system still has the upload
        manager.findRunningUploads = { $0(["task of a closed app"]) }
        manager.findStoppedUploads(delay: 0)
        RunLoop.current.run(until: Date() + 0.5)
        // THEN
        XCTAssertEqual(files.map(\.uploadError), [nil, nil])
        XCTAssertEqual(manager.unsentComments(courseID: "1", assignmentID: "2", userID: "3"), [])

        // WHEN it does not
        manager.findRunningUploads = { $0([]) }
        manager.findStoppedUploads(delay: 0)
        wait(for: [isPageTold], timeout: 10)
        // THEN
        XCTAssertEqual(files.contains { $0.uploadError == nil || $0.isUploading }, false)
        XCTAssertEqual(
            manager.unsentComments(courseID: "1", assignmentID: "2", userID: "3").map(\.text),
            ["A comment with 2 files was not sent."]
        )
    }

    func test_upload_whenAppWasClosedAndNobodySendsTheComment_shouldShowIt() throws {
        let manager = makeManager()
        try addUploadedFile(of: currentSession, id: "5", taskID: "task 1", context: commentContext)

        // WHEN the comment is still being sent
        UploadManager.commentsInProgress.addTasks(fileIDs: ["assignment-2"])
        endUpload(taskID: "task 1", in: manager)
        // THEN
        XCTAssertEqual(files.map(\.uploadError), [nil])

        // WHEN the app has started again since
        UploadManager.commentsInProgress.removeTasks(fileIDs: ["assignment-2"])
        files.first?.taskID = "task 2"
        try databaseClient.save()
        endUpload(taskID: "task 2", in: makeManager())
        // THEN
        XCTAssertEqual(manager.unsentComments(courseID: "1", assignmentID: "2", userID: "3").count, 1)
        // The server has the file, so only the comment goes out again.
        XCTAssertEqual(files.map(\.id), ["5"])
    }

    func test_upload_whenSystemGoesOnAfterTheAppWasClosed_shouldKeepTheCommentInTheListUntilItEnds() throws {
        let manager = makeManager()
        environment.uploadManager = manager
        try addUploadedFile(of: currentSession, id: "5", taskID: "task 1", context: commentContext)
        let comment = SubmissionComment.make(from: .make(id: "7"))
        comment.id = SubmissionComment.placeholderID("assignment-2")
        try databaseClient.save()

        // WHEN the page opens during the upload
        SubmissionComment.removeLeftOver(env: environment)
        RunLoop.current.run(until: Date() + 0.5)
        // THEN
        XCTAssertEqual(comments.map(\.isOnItsWay), [true])

        // WHEN the upload ends
        endUpload(taskID: "task 1", in: manager)
        // THEN
        waitUntil(5, shouldFail: true) { comments.isEmpty }
        XCTAssertEqual(manager.unsentComments(courseID: "1", assignmentID: "2", userID: "3").count, 1)
    }

    func test_unsentComments_whenOneFileIsRefusedAndAnotherOneStillGoesUp_shouldWait() throws {
        let manager = makeManager()
        environment.uploadManager = manager
        try addUploadedFile(of: currentSession, id: nil, taskID: nil, uploadError: "some error", context: commentContext)
        try addUploadedFile(of: currentSession, id: "5", taskID: "task 1", context: commentContext)
        XCTAssertEqual(manager.unsentComments(courseID: "1", assignmentID: "2", userID: "3"), [])
        XCTAssertEqual(manager.isCommentOnItsWay(batchID: "assignment-2"), true)

        // WHEN the last upload ends
        endUpload(taskID: "task 1", in: manager)
        // THEN
        XCTAssertEqual(manager.unsentComments(courseID: "1", assignmentID: "2", userID: "3").count, 1)
        XCTAssertEqual(manager.isCommentOnItsWay(batchID: "assignment-2"), false)
    }

    private var comments: [SubmissionComment] {
        databaseClient.refreshAllObjects()
        return databaseClient.fetch()
    }

    func test_stop_shouldKeepTheWorkAndNotSendItAgain() throws {
        let manager = makeManager()
        environment.uploadManager = manager
        try addUploadedFile(of: currentSession, id: "5", taskID: nil)
        try addUploadedFile(of: currentSession, id: nil, taskID: "task 2")
        let handIn = api.mock(makeHandInRequest(), value: .make())
        handIn.suspend()

        // WHEN the person stops it, and the upload ends at the same moment
        manager.stop(workOf: try XCTUnwrap(files.first))
        endUpload(taskID: "task 2", in: manager)
        // THEN
        XCTAssertEqual(files.map(\.uploadError), ["You canceled the submission.", "You canceled the submission."])
        XCTAssertEqual(files.map(\.isUploading), [false, false])
        XCTAssertEqual(files.contains { $0.localFileURL == nil }, false)

        // WHEN the app starts again
        XCTAssertEqual(manager.stoppedWork(of: currentSession), [])
        StoppedWorkSender(env: environment).send()
        manager.findStoppedUploads(delay: 0)
        RunLoop.current.run(until: Date() + 0.5)
        // THEN
        XCTAssertEqual(handIn.queue.count, 0)
        XCTAssertEqual(files.count, 2)
    }

    func test_stop_whenServerHasNotGivenTheAddress_shouldNotUpload() throws {
        let manager = makeManager()
        try addUploadedFile(of: currentSession, id: nil, taskID: nil)
        let address = api.mock(PostFileUploadTargetRequest(
            context: handInContext,
            body: .init(name: "name.txt", on_duplicate: .rename, parent_folder_path: nil, size: 42)
        ), value: .make())
        address.suspend()
        manager.upload(batch: "assignment-2", to: handInContext)
        XCTAssertEqual(files.map(\.isUploading), [true])

        // WHEN
        manager.stop(workOf: try XCTUnwrap(files.first))
        address.resume()
        // THEN
        XCTAssertEqual(files.map(\.isUploading), [false])
        XCTAssertEqual(files.map(\.uploadError), ["You canceled the submission."])
    }

    func test_stop_whenServerGetsTheHandIn_shouldChangeNothing() throws {
        let manager = makeManager()
        try addUploadedFile(of: currentSession, taskID: "task 1")
        let handIn = api.mock(makeHandInRequest(), value: .make())
        handIn.suspend()
        endUpload(taskID: "task 1", in: manager)
        waitUntil(10, shouldFail: true) { handIn.queue.count == 1 }

        manager.stop(workOf: try XCTUnwrap(files.first))

        XCTAssertEqual(files.map(\.isUploading), [true])
        XCTAssertEqual(files.map(\.uploadError), [nil])
        handIn.resume()
        waitUntil(10, shouldFail: true) { files.isEmpty }
    }

    func test_cancel_whenAnotherManagerHandsIn_shouldNotDelete() throws {
        let manager = makeManager()
        try addUploadedFile(of: currentSession, taskID: "some task")
        let handIn = api.mock(makeHandInRequest(), value: .make())
        handIn.suspend()
        endUpload(taskID: "some task", in: manager)
        waitUntil(10, shouldFail: true) { handIn.queue.count == 1 }

        makeManager().cancel(batchID: "assignment-2")

        XCTAssertEqual(files.count, 1)
        handIn.resume()
        waitUntil(10, shouldFail: true) { files.isEmpty }
    }

    func test_upload_whenAnotherFileHasFailed_shouldNotLookOnItsWay() throws {
        let manager = makeManager()
        try addUploadedFile(of: currentSession, id: "5", taskID: "task 1")
        try addUploadedFile(of: currentSession, id: nil, taskID: nil, uploadError: "some error")

        endUpload(taskID: "task 1", in: manager)

        XCTAssertEqual(files.map(\.isUploading), [false, false])
    }

    // MARK: - Question before another try

    func test_askServer_whenServerRefusesTheQuestion_shouldLetThePersonTry() throws {
        try addUploadedFile(of: currentSession, taskID: nil, uploadError: "some error")
        let file = try XCTUnwrap(files.first)
        let request = GetAssignmentRequest(courseID: "1", assignmentID: "2", include: [.submission])
        var answers: [HandInAnswer] = []

        for status in [403, 404, 500] {
            let response = HTTPURLResponse(url: .make(), statusCode: status, httpVersion: nil, headerFields: nil)
            api.mock(request, response: response, error: NSError.internalError())
            uploadManager.askServer(aboutHandInOf: file) { answers.append($0) }
        }
        drainMainQueue()

        XCTAssertEqual(answers, [.isMissing, .isMissing, .noAnswer])
        XCTAssertEqual(files.count, 1)
    }

    func test_forgetNumbersOfLostFiles_shouldKeepTheNumbersThatTheServerKnows() throws {
        try addUploadedFile(of: currentSession, id: "5", taskID: nil, uploadError: "some error")
        try addUploadedFile(of: currentSession, id: "6", taskID: nil)
        try addUploadedFile(of: currentSession, id: "7", taskID: nil)
        try addUploadedFile(of: currentSession, id: nil, taskID: nil, uploadError: "some error")
        api.mock(GetFileRequest(context: nil, fileID: "5", include: []), value: .make(id: "5"))
        api.mock(GetFileRequest(context: nil, fileID: "6", include: []), error: NSError.internalError())
        // Another file has taken its place
        api.mock(GetFileRequest(context: nil, fileID: "7", include: []), value: .make(id: "8"))
        var isDone = false

        uploadManager.forgetNumbersOfLostFiles(inWorkOf: try XCTUnwrap(files.first)) { isDone = true }
        waitUntil(5, shouldFail: true) { isDone }

        XCTAssertEqual(files.count, 4)
        XCTAssertEqual(files.compactMap(\.id), ["5"])
    }

    func test_forgetNumbersOfLostFiles_whenHandInIsAlreadyOnItsWay_shouldKeepTheNumber() throws {
        try addUploadedFile(of: currentSession, id: "5", taskID: nil, uploadError: "some error")
        let file = try XCTUnwrap(files.first)
        let question = api.mock(GetFileRequest(context: nil, fileID: "5", include: []), error: NSError.internalError())
        question.suspend()
        var isDone = false
        uploadManager.forgetNumbersOfLostFiles(inWorkOf: file) { isDone = true }

        // WHEN an earlier press has started the hand-in before the answer comes
        file.taskID = UploadManager.handInTaskID
        question.resume()
        waitUntil(5, shouldFail: true) { isDone }

        // THEN
        XCTAssertEqual(file.id, "5")
    }

    func test_retry_whenOneFileIsOnTheServer_shouldTakeItsOldErrorAway() throws {
        let manager = makeManager()
        let stopped = KeptReason.stoppedByPerson.text
        try addUploadedFile(of: currentSession, id: "5", taskID: nil, uploadError: stopped)
        try addUploadedFile(of: currentSession, id: nil, taskID: nil, uploadError: stopped)
        let address = api.mock(PostFileUploadTargetRequest(
            context: handInContext,
            body: .init(name: "name.txt", on_duplicate: .rename, parent_folder_path: nil, size: 42)
        ), error: NSError.internalError())
        address.suspend()

        // WHEN
        manager.retry(batchID: "assignment-2", to: handInContext)
        // THEN
        XCTAssertEqual(files.map(\.uploadError), [nil, nil])
        XCTAssertEqual(files.filter(\.isUploading).map(\.id), [nil])

        // WHEN the other file fails again
        address.resume()
        waitUntil(10, shouldFail: true) { files.containsError }
        // THEN
        XCTAssertEqual(files.filter { $0.uploadError != nil }.map(\.id), [nil])
        XCTAssertEqual(files.compactMap(\.uploadError), ["The file could not be uploaded. It is still here."])
    }

    func test_handIn_whenOnlyTheRefusedFileGoesUpAgain_shouldHaveBothNumbers() throws {
        let manager = makeManager()
        // A file that has arrived keeps its number beside the mark
        try addUploadedFile(of: currentSession, id: "5", taskID: nil, uploadError: "The submission did not arrive. The file is still here.")
        try addUploadedFile(of: currentSession, id: "6", taskID: "task 2")
        var sentFileIDs: Set<String> = []
        for fileIDs in [["5", "6"], ["6", "5"]] {
            api.mock(makeHandInRequest(fileIDs: fileIDs)) { _ in
                sentFileIDs = Set(fileIDs)
                return (.make(attachments: fileIDs.map { .make(id: ID($0)) }), nil, nil)
            }
        }

        endUpload(taskID: "task 2", in: manager)

        waitUntil(10, shouldFail: true) { files.isEmpty }
        XCTAssertEqual(sentFileIDs, ["5", "6"])
    }

    // MARK: - Private helpers

    private let commentContext = FileUploadContext.submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil)
    private let handInContext = FileUploadContext.submission(courseID: "1", assignmentID: "2", comment: nil, attempt: 1)

    private func makeManager() -> UploadManager {
        let manager = UploadManager(env: environment, identifier: "StoppedWorkTests")
        manager.process = BackgroundProcess()
        manager.localNotifications = LocalNotificationsInteractor(notificationCenter: notificationCenter)
        return manager
    }

    private func endUpload(taskID: String, in manager: UploadManager) {
        let task = manager.backgroundSession.dataTask(with: URLRequest(url: .make()))
        task.taskID = taskID
        manager.urlSession(manager.backgroundSession, task: task, didCompleteWithError: nil)
    }

    private func makeHandInRequest(fileIDs: [String] = ["5"]) -> CreateSubmissionRequest {
        CreateSubmissionRequest(
            context: .course("1"),
            assignmentID: "2",
            body: .init(submission: .init(text_comment: nil, group_comment: nil, submission_type: .online_upload, file_ids: fileIDs))
        )
    }

    private var files: [File] {
        databaseClient.refreshAllObjects()
        return databaseClient.fetch()
    }

    private func show(_ session: LoginSession) {
        environment.currentSession = session
        environment.api = API(session)
    }

    private func makeWork(attempt: Int?, fileIDs: Set<String>? = nil) -> StoppedWork {
        StoppedWork(
            batchID: "assignment-2",
            context: .submission(courseID: "1", assignmentID: "2", comment: nil, attempt: attempt),
            createdAt: testData.createdAt,
            fileIDs: fileIDs
        )
    }

    private func makeAssignment(attempt: Int, submittedAt: Date, fileIDs: [String] = []) -> APIAssignment {
        .make(
            can_submit: true,
            submission: .make(attachments: fileIDs.map { .make(id: ID($0)) }, attempt: attempt, submitted_at: submittedAt)
        )
    }

    private func addUploadedFile(
        of session: LoginSession,
        id: String? = "5",
        taskID: String? = "some task",
        uploadError: String? = nil,
        context: FileUploadContext? = nil
    ) throws {
        let file: File = databaseClient.insert()
        file.filename = "name.txt"
        file.batchID = "assignment-2"
        file.localFileURL = UnsentWorkFolder.shared.uploads.appendingPathComponent("StoppedWorkTests \(id ?? "")/name.txt")
        file.id = id
        file.taskID = taskID
        file.uploadError = uploadError
        file.createdAt = testData.createdAt
        file.setUser(session: session)
        file.context = context ?? handInContext
        try databaseClient.save()
        UnsentWorkFolder.shared.setStoppedByLogin(false, for: file)
    }

    /// - returns: The tokens of the hand-ins that the server has taken.
    private func mockServer(refreshToken: String) -> () -> [String?] {
        let lock = NSLock()
        var tokens: [String?] = []
        api.mock(makeHandInRequest()) { request in
            let token = request.value(forHTTPHeaderField: HttpHeader.authorization)
            guard token == "Bearer new token" else {
                return (nil, HTTPURLResponse(url: .make(), statusCode: 401, httpVersion: nil, headerFields: nil), NSError.internalError())
            }
            lock.withLock { tokens.append(token) }
            return (.make(), nil, nil)
        }
        let client = APIVerifyClient(authorized: true, base_url: api.baseURL, client_id: "client id", client_secret: "client secret")
        api.mock(
            PostLoginOAuthRequest(client: client, refreshToken: refreshToken),
            data: Data(#"{ "error": "invalid_grant", "error_description": "some text" }"#.utf8)
        )
        api.mock(
            GetAssignmentRequest(courseID: "1", assignmentID: "2", include: [.submission]),
            value: .make(can_submit: true, submission: nil)
        )
        return { lock.withLock { tokens } }
    }
}
