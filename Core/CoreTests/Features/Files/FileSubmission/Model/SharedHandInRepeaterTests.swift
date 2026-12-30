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

    override func setUp() {
        super.setUp()
        decisions = []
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

    // MARK: - It cannot go out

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

    private func decide() {
        let count = decisions.count
        SharedHandInRepeater(
            id: handIn.objectID,
            account: currentSession,
            context: databaseClient,
            api: api,
            localNotifications: LocalNotificationsInteractor(notificationCenter: notificationCenter)
        ).decide { [unowned self] decision in
            XCTAssertEqual(Thread.isMainThread, true)
            switch decision {
            case .send: decisions.append("send")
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
