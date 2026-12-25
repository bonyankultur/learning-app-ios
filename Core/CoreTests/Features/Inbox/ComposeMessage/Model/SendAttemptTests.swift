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
import XCTest

final class SendAttemptTests: XCTestCase {

    private static let testData = (
        start: Date.make(year: 2025, month: 9, day: 15, hour: 10),
        userID: "7",
        subject: "some subject",
        body: "some text"
    )
    private lazy var testData = Self.testData

    // MARK: - Can have arrived

    func test_canHaveArrived() {
        // WHEN the message never left the phone, or the server said no
        for error in [
            URLError(.notConnectedToInternet) as Error,
            URLError(.cannotFindHost),
            NSError.instructureError("some error", code: HttpError.badRequest),
            NSError.instructureError("some error", code: HttpError.forbidden),
            APIError.unauthorized(localizedMessage: "some error")
        ] {
            // THEN
            XCTAssertEqual(SendAttempt.canHaveArrived(after: error), false, "\(error)")
        }

        // WHEN the answer is missing or unclear
        for error in [
            URLError(.timedOut) as Error,
            URLError(.networkConnectionLost),
            NSError.instructureError("some error", code: HttpError.unexpected),
            NSError.internalError()
        ] {
            // THEN
            XCTAssertEqual(SendAttempt.canHaveArrived(after: error), true, "\(error)")
        }
    }

    // MARK: - Same message

    func test_isSame() {
        let testee = makeAttempt(recipientIDs: ["1", "2"])

        XCTAssertEqual(testee.isSame(as: makeParameters(recipientIDs: ["2", "1"]), isAnswer: false), true)
        XCTAssertEqual(testee.isSame(as: makeParameters(recipientIDs: ["2", "1"]), isAnswer: true), false)
        XCTAssertEqual(testee.isSame(as: makeParameters(recipientIDs: ["1"]), isAnswer: false), false)
        XCTAssertEqual(testee.isSame(as: makeParameters(body: "other text", recipientIDs: ["1", "2"]), isAnswer: false), false)
    }

    // MARK: - Answer

    func test_outcome_ofAnswer() {
        let testee = makeAttempt(attachmentIDs: ["42"], isAnswer: true)
        let outcome = { (message: APIConversationMessage) in
            testee.outcome(in: [message], userID: Self.testData.userID, serverClock: 0)
        }

        XCTAssertEqual(outcome(makeMessage()), .sent)
        // Each of these is another message
        XCTAssertEqual(outcome(makeMessage(at: -60)), .notSent)
        XCTAssertEqual(outcome(makeMessage(body: "other text")), .notSent)
        XCTAssertEqual(outcome(makeMessage(authorID: "8")), .notSent)
        XCTAssertEqual(outcome(makeMessage(attachments: [])), .notSent)
    }

    func test_outcome_whenClockOfPhoneIsWrong_shouldUseTheOneOfTheServer() {
        let testee = makeAttempt(attachmentIDs: ["42"], isAnswer: true)
        let message = makeMessage(at: -600)

        XCTAssertEqual(testee.outcome(in: [message], userID: testData.userID, serverClock: -601), .sent)
        XCTAssertEqual(testee.outcome(in: [message], userID: testData.userID, serverClock: 0), .notSent)
    }

    // MARK: - New message

    func test_outcome_ofNewMessage() {
        let testee = makeAttempt(recipientIDs: ["1", "2"])
        let outcome = { (conversation: APIConversation) in
            testee.outcome(in: [conversation], isComplete: true, serverClock: 0)
        }

        XCTAssertEqual(outcome(makeConversation()), .sent)
        XCTAssertEqual(outcome(makeConversation(at: -60)), .notSent)
        XCTAssertEqual(outcome(makeConversation(subject: "other subject")), .notSent)
        XCTAssertEqual(outcome(makeConversation(shown: "other text")), .notSent)
    }

    func test_outcome_whenTextIsLong_shouldCompareWhatCanvasShows() {
        let body = String(repeating: "abc ", count: 50)
        let testee = makeAttempt(body: body)

        XCTAssertEqual(
            testee.outcome(in: [makeConversation(shown: String(body.prefix(97)) + "...")], isComplete: true, serverClock: 0),
            .sent
        )
    }

    // MARK: - One message to each

    func test_outcome_whenEachReceiverGetsAMessage() {
        let testee = makeAttempt(recipientIDs: ["1", "2", "3"], isBulk: true)
        let old = makeConversation(at: -60, audience: ["2"])

        // WHEN only some have got it
        var conversations = [makeConversation(audience: ["1"]), makeConversation(audience: ["3"]), old]
        // THEN
        XCTAssertEqual(testee.outcome(in: conversations, isComplete: true, serverClock: 0), .missing(recipientIDs: ["2"]))

        // WHEN the list goes back to a time before the start
        // THEN it has all that count, also if there are older ones
        XCTAssertEqual(testee.outcome(in: conversations, isComplete: false, serverClock: 0), .missing(recipientIDs: ["2"]))

        // WHEN the list can lack some
        conversations.removeLast()
        // THEN
        XCTAssertEqual(testee.outcome(in: conversations, isComplete: false, serverClock: 0), .unclear)

        // WHEN all have got it
        conversations.append(makeConversation(audience: ["2"]))
        // THEN
        XCTAssertEqual(testee.outcome(in: conversations, isComplete: true, serverClock: 0), .sent)
    }

    func test_outcome_whenAReceiverIsAWholeGroup_shouldBeUnclear() {
        let testee = makeAttempt(recipientIDs: ["course_1_teachers"], isBulk: true)

        XCTAssertEqual(testee.outcome(in: [makeConversation(audience: ["1"])], isComplete: true, serverClock: 0), .unclear)
    }

    // MARK: - Private helpers

    private func makeParameters(
        body: String = SendAttemptTests.testData.body,
        recipientIDs: [String] = ["1"],
        attachmentIDs: [String] = [],
        isBulk: Bool = false
    ) -> MessageParameters {
        .init(
            subject: testData.subject,
            body: body,
            recipientIDs: recipientIDs,
            attachmentIDs: attachmentIDs,
            bulkMessage: isBulk
        )
    }

    private func makeAttempt(
        body: String = SendAttemptTests.testData.body,
        recipientIDs: [String] = ["1"],
        attachmentIDs: [String] = [],
        isAnswer: Bool = false,
        isBulk: Bool = false
    ) -> SendAttempt {
        .init(
            parameters: makeParameters(body: body, recipientIDs: recipientIDs, attachmentIDs: attachmentIDs, isBulk: isBulk),
            isAnswer: isAnswer,
            startedAt: testData.start
        )
    }

    private func makeMessage(
        at seconds: TimeInterval = 1,
        body: String = SendAttemptTests.testData.body,
        authorID: String = SendAttemptTests.testData.userID,
        attachments: [APIFile] = [.make()]
    ) -> APIConversationMessage {
        .make(created_at: testData.start.addingTimeInterval(seconds), body: body, author_id: authorID, attachments: attachments)
    }

    private func makeConversation(
        at seconds: TimeInterval = 1,
        subject: String = SendAttemptTests.testData.subject,
        shown: String = SendAttemptTests.testData.body,
        audience: [String] = ["1", "2"]
    ) -> APIConversation {
        .make(
            subject: subject,
            last_authored_message: shown,
            last_authored_message_at: testData.start.addingTimeInterval(seconds),
            audience: audience
        )
    }
}
