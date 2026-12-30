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

final class SharedHandInRepeaterTests: CoreTestCase {

    private var handIn: FileSubmission!
    private var decisions: [String] = []
    private var shareDate: Date?

    override func setUp() {
        super.setUp()
        decisions = []
        shareDate = Clock.now - 3600
    }

    override func tearDown() {
        handIn = nil
        super.tearDown()
    }

    // MARK: - The server has it

    func test_decide_whenTheServerHasTheWork_shouldNotSendIt() throws {
        try makeHandIn(fileIDs: ["5"])
        mockSubmission(fileIDs: ["5"])

        decide()

        XCTAssertEqual(decisions, ["hasArrived"])
        XCTAssertEqual(handIn.state, .submitted)
    }

    /// The card must not become green for other work.
    func test_decide_whenTheServerHasAnOlderHandIn_shouldSend() throws {
        try makeHandIn(fileIDs: ["5"])
        mockSubmission(fileIDs: ["1"])
        mockAssignment(.make(id: "2"))

        decide()

        XCTAssertEqual(decisions, ["send"])
        XCTAssertEqual(handIn.isSubmitted, false)
    }

    func test_decide_whenTheUploadHasFailed_shouldNotAskForTheWork() throws {
        try makeHandIn(fileIDs: ["5", nil])
        mockAssignment(.make(id: "2"))

        decide()

        XCTAssertEqual(decisions, ["send"])
    }

    func test_decide_withoutAnAnswer_shouldSendNothing() throws {
        // WHEN all files are there
        try makeHandIn(fileIDs: ["5"])
        api.mock(submissionRequest, error: URLError(.notConnectedToInternet))
        mockAssignment(.make(id: "2"))
        decide()
        // WHEN one is not
        try makeHandIn(fileIDs: [nil])
        api.mock(assignmentRequest, error: URLError(.notConnectedToInternet))
        decide()

        XCTAssertEqual(decisions, ["noAnswer", "noAnswer"])
    }

    /// The old work would go over it without a word.
    func test_decide_whenThePersonHasHandedInSomethingElseSince_shouldSendOnlyAfterAYes() throws {
        try makeHandIn(fileIDs: [nil])

        // WHEN it is older than the sharing
        mockAssignment(.make(id: "2", submission: .make(submitted_at: Clock.now - 7200)))
        decide()
        // WHEN it is newer
        mockAssignment(.make(id: "2", submission: .make(submitted_at: Clock.now - 60)))
        decide()
        decide(overNewer: true)
        // WHEN nobody knows when the file was shared
        shareDate = nil
        mockAssignment(.make(id: "2", submission: .make(submitted_at: Clock.now - 7200)))
        decide()

        XCTAssertEqual(decisions, [
            "send",
            "There is a newer submission for this assignment.",
            "send",
            "There is a newer submission for this assignment."
        ])
    }

    func test_decide_whenTheHandInIsNotFound_shouldNeverSayThatItHasArrived() throws {
        try makeHandIn(fileIDs: ["5"])
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = NSPersistentStoreCoordinator(managedObjectModel: .core)

        decide(context: context)

        XCTAssertEqual(decisions, ["noAnswer"])
    }

    // MARK: - It cannot go out

    func test_decide_whenTheAssignmentIsGoneOrThePersonHasLeft_shouldSayThatItTakesNothing() throws {
        try makeHandIn(fileIDs: [nil])

        for status in [404, 403] {
            let refusal = HTTPURLResponse(url: .make(), statusCode: status, httpVersion: nil, headerFields: nil)
            api.mock(assignmentRequest, response: refusal, error: NSError.instructureError("some error"))
            decide()
        }

        XCTAssertEqual(decisions, Array(repeating: "This assignment takes no more submissions.", count: 2))
    }

    func test_decide_whenTheServerTakesNothingMore_shouldSayWhy() throws {
        try makeHandIn(fileIDs: [nil])

        mockAssignment(.make(can_submit: false, id: "2"))
        decide()
        mockAssignment(.make(id: "2", locked_for_user: true))
        decide()
        mockAssignment(.make(allowed_attempts: 2, can_submit: false, id: "2", submission: .make(attempt: 2)))
        decide()
        mockAssignment(.make(allowed_extensions: ["pdf"], id: "2"))
        decide()

        XCTAssertEqual(decisions, [
            "This assignment takes no more submissions.",
            "This assignment takes no more submissions.",
            "You have no attempts left.",
            "The assignment takes pdf."
        ])
    }

    /// The teacher would get a part of the work.
    func test_decide_whenAFileIsGone_shouldNotSendTheOthers() throws {
        mockAssignment(.make(id: "2"))

        try makeHandIn(fileIDs: [nil])
        try FileManager.default.removeItem(at: XCTUnwrap(handIn.files.first).localFileURL)
        decide()
        try makeHandIn(fileIDs: [nil, nil])
        try FileManager.default.removeItem(at: XCTUnwrap(handIn.files.first).localFileURL)
        decide()

        XCTAssertEqual(decisions, [
            "The file is no longer here. Share it again from the app where you have it.",
            "Not all files are still here. Share them again from the app where you have them."
        ])
    }

    func test_canBeTriedAgain() {
        XCTAssertEqual(SharedHandInTry.noAnswer.canBeTriedAgain, true)
        XCTAssertEqual(SharedHandInTry.filesAreGone(fileCount: 1).canBeTriedAgain, false)
        XCTAssertEqual(SharedHandInTry.refused(text: "some text").canBeTriedAgain, false)
    }

    // MARK: - Private helpers

    private let assignmentRequest = GetAssignmentRequest(courseID: "1", assignmentID: "2", include: [.submission, .can_submit])
    private var submissionRequest: GetSubmissionRequest {
        GetSubmissionRequest(context: .course("1"), assignmentID: "2", userID: currentSession.userID)
    }

    private func mockAssignment(_ assignment: APIAssignment) {
        api.mock(assignmentRequest, value: assignment)
    }

    private func mockSubmission(fileIDs: [String]) {
        api.mock(submissionRequest, value: .make(attachments: fileIDs.map { .make(id: ID($0)) }))
    }

    private func decide(overNewer: Bool = false, context: NSManagedObjectContext? = nil) {
        let count = decisions.count
        SharedHandInRepeater(
            id: handIn.objectID,
            account: currentSession,
            context: context ?? databaseClient,
            api: api,
            shareDate: { [unowned self] _ in shareDate },
            localNotifications: LocalNotificationsInteractor(notificationCenter: notificationCenter)
        ).decide(overNewer: overNewer) { [unowned self] decision in
            XCTAssertEqual(Thread.isMainThread, true)
            switch decision {
            case .send(let taskIDs):
                XCTAssertEqual(taskIDs, Set(handIn.files.map { $0.objectID.uriRepresentation().absoluteString }))
                decisions.append("send")
            case .end(.hasArrived): decisions.append("hasArrived")
            case .end(.noAnswer): decisions.append("noAnswer")
            case .end(let result): decisions.append(result.text ?? "")
            }
        }
        waitUntil(5) { decisions.count > count }
    }

    private func makeHandIn(fileIDs: [String?]) throws {
        handIn = databaseClient.insert()
        handIn.courseID = "1"
        handIn.assignmentID = "2"
        handIn.assignmentName = "some name"
        for id in fileIDs {
            let url = workingDirectory.appendingPathComponent("\(Foundation.UUID().uuidString)/name.txt")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "some text".write(to: url, atomically: true, encoding: .utf8)
            let item: FileUploadItem = databaseClient.insert()
            item.localFileURL = url
            item.apiID = id
            item.uploadError = id == nil ? "some error" : nil
            item.fileSubmission = handIn
        }
        try databaseClient.save()
    }
}
