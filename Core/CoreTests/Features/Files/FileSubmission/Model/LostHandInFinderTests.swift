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

final class LostHandInFinderTests: CoreTestCase {

    private var testee: LostHandInFinder!
    private var isOpen = true
    private var isBusy = false
    private var running: Set<String>? = []
    private var clockError: TimeInterval = 0
    private var checkCount = 0
    private var shareDate: Date?

    override func setUp() {
        super.setUp()
        isOpen = true
        isBusy = false
        running = []
        clockError = 0
        checkCount = 0
        shareDate = Clock.now - 7200
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    // MARK: - Uploads

    func test_whenIOSHasNoUploadForAFile_shouldSayThatItIsNotHandedIn() throws {
        let handIn = try makeHandIn(fileIDs: ["some id", nil])

        start()

        XCTAssertEqual(handIn.state, .failedUpload)
        XCTAssertEqual(handIn.files.first { $0.apiID != nil }?.uploadError, nil)
        XCTAssertEqual(handIn.files.first { $0.apiID == nil }?.uploadError, "There was an unexpected error. Please try again.")
        XCTAssertEqual(notificationCenter.requests.map(\.content.title), ["Not handed in"])
        XCTAssertEqual(checkCount, 1)
    }

    func test_whenTheUploadStillRuns_shouldLeaveIt() throws {
        let handIn = try makeHandIn(fileIDs: [nil])
        running = try [XCTUnwrap(handIn.files.first).objectID.uriRepresentation().absoluteString]

        start()

        assertIsUntouched(handIn)
        XCTAssertEqual(checkCount, 1)
    }

    func test_whenTheAnswerComesDuringTheWait_shouldLeaveIt() throws {
        let handIn = try makeHandIn(fileIDs: [nil, nil])

        start(until: { false }, meanwhile: {
            handIn.files.first?.apiID = "some id"
            try? self.databaseClient.save()
        })

        assertIsUntouched(handIn)
        XCTAssertEqual(checkCount, 1)
    }

    /// iOS perhaps shows the upload only to the share sheet, but that one saves how far it is.
    func test_whenTheUploadMovesDuringTheWait_shouldLeaveIt() throws {
        let handIn = try makeHandIn(fileIDs: [nil])

        start(until: { false }, meanwhile: {
            handIn.files.first?.bytesUploaded += 42
            try? self.databaseClient.save()
        })

        assertIsUntouched(handIn)
        XCTAssertEqual(checkCount, 1)
    }

    /// The share sheet has the connection, and iOS shows its uploads to nobody else.
    func test_whenTheAppCannotKnowTheUploads_shouldAskAtTheNextOpening() throws {
        let handIn = try makeHandIn(fileIDs: [nil])
        running = nil

        start()
        assertIsUntouched(handIn)

        running = []
        start(until: { self.checkCount == 2 })
        XCTAssertEqual(handIn.state, .failedUpload)
    }

    /// iOS wakes the app with the answer, and the timer has ended already.
    func test_whenTheAppHasSlept_shouldWaitOnceMore() throws {
        let handIn = try makeHandIn(fileIDs: [nil])

        start(until: { false }, meanwhile: { self.clockError = 600 }, time: 0.4)
        assertIsUntouched(handIn)
        XCTAssertEqual(checkCount, 0)

        waitUntil(5) { checkCount == 1 }
        XCTAssertEqual(handIn.state, .failedUpload)
    }

    // MARK: - Somebody works with it

    func test_whenTheFileWasSharedLessThanAnHourAgo_shouldLeaveItToTheShareSheet() throws {
        let handIn = try makeHandIn(fileIDs: [nil])
        shareDate = Clock.now - 1800

        start()

        assertIsUntouched(handIn)
        // THEN nothing says that the connection is not needed
        XCTAssertEqual(checkCount, 0)
    }

    func test_whileTheAppHandsIn_shouldWait() throws {
        let handIn = try makeHandIn(fileIDs: [nil])
        isBusy = true

        start(until: { false })
        assertIsUntouched(handIn)
        XCTAssertEqual(checkCount, 0)

        // WHEN that has ended
        isBusy = false
        waitUntil(5) { checkCount == 1 }
        // THEN
        XCTAssertEqual(handIn.state, .failedUpload)
    }

    func test_whenThePersonHasLeft_shouldLeaveIt() throws {
        let handIn = try makeHandIn(fileIDs: [nil])

        start(until: { self.checkCount == 1 }, meanwhile: { self.isOpen = false })

        assertIsUntouched(handIn)
        XCTAssertEqual(checkCount, 1)
    }

    func test_whenItIsDoneOrHasFailedOrWasPutAway_shouldLeaveIt() throws {
        let handIns = try (0..<3).map { _ in try makeHandIn(fileIDs: [nil]) }
        handIns[0].isSubmitted = true
        handIns[1].submissionError = "some error"
        handIns[2].isHiddenOnDashboard = true
        try databaseClient.save()

        start()

        XCTAssertEqual(handIns.flatMap(\.files).compactMap(\.uploadError), [])
        XCTAssertEqual(notificationCenter.requests.count, 0)
    }

    // MARK: - All files are there

    func test_whenTheServerHasTheWork_shouldBeHandedIn() throws {
        let handIn = try makeHandIn(fileIDs: ["5", "6"])
        mockServer(fileIDs: ["6", "5"])

        start(until: { handIn.isSubmitted })

        XCTAssertEqual(handIn.state, .submitted)
        XCTAssertEqual(notificationCenter.requests.count, 0)
    }

    /// The server leaves out a file that it does not find, and says yes.
    func test_whenTheServerHasOnlyOneOfTheFiles_shouldBeHandedInAndSayWhatIsMissing() throws {
        let handIn = try makeHandIn(fileIDs: ["5", "6"])
        mockServer(fileIDs: ["6"])

        start(until: { handIn.isSubmitted })

        XCTAssertEqual(handIn.state, .submitted)
        XCTAssertEqual(notificationCenter.requests.map(\.content.title), ["Handed in, but one file is missing"])
    }

    func test_whenThePersonHasHandedInSomethingElseSince_shouldFindTheOlderAttempt() throws {
        let handIn = try makeHandIn(fileIDs: ["5"])
        mockServer(fileIDs: ["42"], olderFileIDs: ["5"])

        start(until: { handIn.isSubmitted })

        XCTAssertEqual(handIn.state, .submitted)
        XCTAssertEqual(notificationCenter.requests.count, 0)
    }

    func test_whenTheAppHandsInDuringTheQuestion_shouldNotBelieveTheOldAnswer() throws {
        let handIn = try makeHandIn(fileIDs: ["5"])
        var questionCount = 0
        api.mock(submissionRequest) { [unowned self] _ in
            questionCount += 1
            // WHEN the last answer of iOS comes in this moment
            isBusy = questionCount == 1
            return (.make(attachments: questionCount == 1 ? [] : [.make(id: "5")]), nil, nil)
        }

        start(until: { questionCount == 1 })
        // THEN
        assertIsUntouched(handIn)

        // WHEN that has ended
        isBusy = false
        waitUntil(5) { handIn.isSubmitted }
        // THEN
        XCTAssertEqual(handIn.state, .submitted)
        XCTAssertEqual(questionCount, 2)
    }

    func test_whenTheServerDoesNotHaveTheWork_shouldSayIt() throws {
        let handIn = try makeHandIn(fileIDs: ["5", "6"])
        mockServer(fileIDs: ["42"])

        start(until: { handIn.submissionError != nil })

        XCTAssertEqual(handIn.isSubmitted, false)
        XCTAssertEqual(handIn.submissionError, "There was an unexpected error. Please try again.")
        XCTAssertEqual(notificationCenter.requests.map(\.content.title), ["Not handed in"])
    }

    func test_whenTheServerDoesNotAnswer_shouldAskAtTheNextOpening() throws {
        let handIn = try makeHandIn(fileIDs: ["5"])
        api.mock(submissionRequest, error: URLError(.notConnectedToInternet))

        start(until: { false })
        assertIsUntouched(handIn)

        mockServer(fileIDs: ["5"])
        start(until: { handIn.isSubmitted })
        XCTAssertEqual(handIn.isSubmitted, true)
    }

    // MARK: - Private helpers

    private var submissionRequest: GetSubmissionRequest {
        GetSubmissionRequest(context: .course("1"), assignmentID: "2", userID: currentSession.userID)
    }

    private func mockServer(fileIDs: [String], olderFileIDs: [String] = []) {
        let makeFiles = { (ids: [String]) -> [APIFile] in ids.map { .make(id: ID($0)) } }
        api.mock(submissionRequest, value: .make(
            attachments: makeFiles(fileIDs),
            submission_history: [.make(attachments: makeFiles(olderFileIDs)), .make(attachments: makeFiles(fileIDs))]
        ))
    }

    /// - parameters:
    ///   - isDone: When the test can go on. If it never comes, the test waits half a second.
    private func start(until isDone: (() -> Bool)? = nil, meanwhile: () -> Void = {}, time: TimeInterval = 0.1) {
        testee = LostHandInFinder(
            account: currentSession,
            database: database,
            api: api,
            times: .init(uploads: time, lastRequest: time),
            shareDate: { [unowned self] _ in shareDate },
            now: { [unowned self] in Date() + clockError },
            localNotifications: LocalNotificationsInteractor(notificationCenter: notificationCenter)
        )
        testee.start(
            isOpen: { [unowned self] in isOpen },
            isBusy: { [unowned self] in isBusy },
            findRunningUploads: { [unowned self] completion in completion(running) },
            uploadsAreChecked: { [unowned self] in checkCount += 1 }
        )
        meanwhile()
        let isDone = isDone ?? { self.checkCount == 1 }
        waitUntil(0.5) { isDone() }
        drainMainQueue()
    }

    private func assertIsUntouched(_ handIn: FileSubmission, line: UInt = #line) {
        XCTAssertEqual(handIn.isSubmitted, false, line: line)
        XCTAssertEqual(handIn.submissionError, nil, line: line)
        XCTAssertEqual(handIn.files.compactMap(\.uploadError), [], line: line)
        XCTAssertEqual(notificationCenter.requests.count, 0, line: line)
    }

    private func makeHandIn(fileIDs: [String?]) throws -> FileSubmission {
        let handIn: FileSubmission = databaseClient.insert()
        handIn.courseID = "1"
        handIn.assignmentID = "2"
        handIn.assignmentName = "some name"
        for id in fileIDs {
            let item: FileUploadItem = databaseClient.insert()
            item.localFileURL = URL(fileURLWithPath: "/some/share-submit/folder/name.txt")
            item.apiID = id
            item.fileSubmission = handIn
        }
        try databaseClient.save()
        return handIn
    }
}
