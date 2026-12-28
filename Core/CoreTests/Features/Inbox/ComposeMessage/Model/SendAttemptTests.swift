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
            NSError.instructureError("some error", code: HttpError.tooLarge),
            NSError.instructureError("some error", code: HttpError.tooManyRequests),
            APIError.unauthorized(localizedMessage: "some error")
        ] {
            // THEN
            XCTAssertEqual(SendAttempt.canHaveArrived(after: error, seconds: 0.2), false, "\(error)")
        }

        // WHEN the network went away in the middle
        // THEN
        XCTAssertEqual(SendAttempt.canHaveArrived(after: URLError(.notConnectedToInternet), seconds: 7), true)
        XCTAssertEqual(SendAttempt.canHaveArrived(after: URLError(.cannotFindHost), seconds: 7), false)

        // WHEN the answer is missing or unclear
        for error in [
            URLError(.timedOut) as Error,
            URLError(.networkConnectionLost),
            NSError.instructureError("some error", code: HttpError.unexpected),
            NSError.internalError()
        ] {
            // THEN
            XCTAssertEqual(SendAttempt.canHaveArrived(after: error, seconds: 0.2), true, "\(error)")
        }
    }

    func test_isOver_shouldBeOnlyAfterAnAnswerOfTheServerItself() {
        let answer = { status in
            NSError.refused("some error", by: HTTPURLResponse(url: .make(), statusCode: status, httpVersion: nil, headerFields: nil))
        }

        XCTAssertEqual(SendAttempt.isOver(after: answer(500)), true)
        // It can have saved the message before
        XCTAssertEqual(SendAttempt.canHaveArrived(after: answer(500), seconds: 0.2), true)

        for error in [answer(503) as Error, URLError(.timedOut), URLError(.networkConnectionLost), NSError.internalError()] {
            XCTAssertEqual(SendAttempt.isOver(after: error), false, "\(error)")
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

    func test_conversationCount() {
        XCTAssertEqual(makeAttempt(recipientIDs: ["1", "2"]).conversationCount, 1)
        XCTAssertEqual(makeAttempt(recipientIDs: ["1", "2"], isBulk: true).conversationCount, 2)
        XCTAssertEqual(makeAttempt(recipientIDs: ["1", "2"], isAnswer: true, isBulk: true).conversationCount, 1)
    }

    // MARK: - Answer

    func test_outcome_ofAnswer() {
        let testee = makeAttempt(fileIDs: ["41"], isAnswer: true)
        let outcome = { (message: APIConversationMessage) in
            testee.outcome(inAnswered: .make(messages: [message]), userID: Self.testData.userID, serverClock: 0)
        }

        XCTAssertEqual(outcome(makeMessage(fileIDs: ["41"])), .sent)
        // Each of these is another message
        XCTAssertEqual(outcome(makeMessage(at: -60, fileIDs: ["41"])), .notSent)
        XCTAssertEqual(outcome(makeMessage(body: "other text", fileIDs: ["41"])), .notSent)
        XCTAssertEqual(outcome(makeMessage(authorID: "8", fileIDs: ["41"])), .notSent)
        XCTAssertEqual(outcome(makeMessage(fileIDs: ["41", "42"])), .notSent)
        // Canvas can have left the file out
        XCTAssertEqual(outcome(makeMessage(fileIDs: [])), .unclear)
        // Another file, or other people of the conversation
        XCTAssertEqual(outcome(makeMessage(fileIDs: ["42"])), .unclear)
        XCTAssertEqual(outcome(makeMessage(fileIDs: ["41"], receivers: ["2"])), .unclear)
    }

    func test_outcome_whenTwoMessagesFit_shouldBeUnclear() {
        let answers = APIConversation.make(messages: [makeMessage(), makeMessage(at: 2)])

        XCTAssertEqual(makeAttempt(isAnswer: true).outcome(inAnswered: answers, userID: testData.userID, serverClock: 0), .unclear)
        XCTAssertEqual(
            outcome(of: makeAttempt(), in: [makeConversation(audience: ["1"]), makeConversation(at: 2, audience: ["1"])]),
            .unclear
        )
    }

    // MARK: - Two equal answers

    func test_search_whenAnEqualMessageWasThereBefore_shouldNotTakeItForThisOne() {
        var testee = makeAttempt(isAnswer: true)
        testee.otherMessageIDs = ["1"]

        // WHEN only the other one is there, also if it is known to be not sent
        XCTAssertEqual(search(testee, in: [("1", 1)]).outcome, .notSent)

        // WHEN this one has arrived too
        let found = search(testee, in: [("2", 3), ("1", 1)])
        // THEN
        XCTAssertEqual(found.outcome, .sent)
        XCTAssertEqual(found.messageIDs, ["2"])
    }

    func test_search_whenSeveralEqualOnesWait_shouldBeSentOnlyIfAllAreThere() {
        let attempts = [0, 10, 20].map { makeAttempt(isAnswer: true, at: $0) }
        let testees = attempts.indices.map { index in
            var testee = attempts[index]
            testee.countTwins(among: attempts.enumerated().filter { $0.offset != index }.map(\.element))
            return testee
        }

        XCTAssertEqual(testees.map { search($0, in: []).outcome }, [.notSent, .notSent, .notSent])
        // Nobody knows which of them it is
        XCTAssertEqual(testees.map { search($0, in: [("1", 21), ("2", 22)]).outcome }, [.unclear, .unclear, .unclear])
        // Each has one of its own
        let all = [("3", 23), ("2", 22), ("1", 21)] as [(id: String, seconds: TimeInterval)]
        XCTAssertEqual(testees.map { search($0, in: all).outcome }, [.sent, .sent, .sent])
        XCTAssertEqual(testees.map { search($0, in: all).messageIDs }, [["1"], ["2"], ["3"]])
    }

    func test_search_whenOnlyAMuchLaterOneHasArrived_shouldNotTakeItForTheFirst() {
        var first = makeAttempt(isAnswer: true)
        var second = makeAttempt(isAnswer: true, at: 720)
        (first, second) = (counted(first, second), counted(second, first))

        XCTAssertEqual(search(first, in: [("2", 721)]).outcome, .unclear)
        XCTAssertEqual(search(second, in: [("2", 721)]).outcome, .unclear)
        XCTAssertEqual(search(first, in: [("1", 1), ("2", 721)]).messageIDs, ["1"])
    }

    func test_search_whenAnEqualOneWasTakenWithoutItsID_shouldNotTakeItsMessage() {
        var testee = makeAttempt(isAnswer: true, at: 10)
        let first = makeAttempt(isAnswer: true)
        testee.takenEqualOnes = [first.startedAt: 1]
        testee.countTwins(among: [])

        XCTAssertEqual(search(testee, in: [("1", 11)]).outcome, .unclear)
        let found = search(testee, in: [("2", 12), ("1", 11)])
        XCTAssertEqual(found.outcome, .sent)
        XCTAssertEqual(found.messageIDs, ["2"])

        // WHEN its draft is still there for a moment
        testee.countTwins(among: [first])
        // THEN
        XCTAssertEqual(testee.twinsBefore, 1)
    }

    func test_search_whenTheMessageOfTheTakenOneIsFromBefore_shouldNotWaitForIt() {
        var testee = makeAttempt(isAnswer: true, at: 120)
        testee.takenEqualOnes = [testData.start: 1]
        testee.countTwins(among: [])

        XCTAssertEqual(search(testee, in: [("1", 1)]).outcome, .notSent)
        let found = search(testee, in: [("2", 121), ("1", 1)])
        XCTAssertEqual(found.outcome, .sent)
        XCTAssertEqual(found.messageIDs, ["2"])

        // WHEN Canvas has not put the first one into the conversation yet, or the message from before belongs to another answer
        XCTAssertEqual(search(testee, in: [("2", 121)]).outcome, .unclear)
        testee.otherMessageIDs = ["1"]
        // THEN
        XCTAssertEqual(search(testee, in: [("2", 121), ("1", 1)]).outcome, .unclear)
    }

    func test_countTwins_shouldLeaveOutOthers() {
        var testee = makeAttempt(isAnswer: true)

        testee.countTwins(among: [
            makeAttempt(body: "other text", isAnswer: true),
            makeAttempt(recipientIDs: ["2"], isAnswer: true),
            makeAttempt()
        ])

        XCTAssertEqual(testee.twinsBefore, 0)
        XCTAssertEqual(testee.twinsAfter, 0)
    }

    func test_decode_ofADraftWithoutThisMemory() throws {
        let attempt = makeAttempt(isAnswer: true)
        let data = try JSONEncoder().encode(attempt)
        XCTAssertEqual(String(data: data, encoding: .utf8)?.contains("otherMessageIDs"), false)

        let testee = try JSONDecoder().decode(SendAttempt.self, from: data)

        XCTAssertEqual(testee, attempt)
        XCTAssertEqual(search(testee, in: [("1", 1)]).outcome, .sent)
    }

    func test_outcome_whenThePersonHasSentItTwoTimes_shouldKnowBoth() {
        var testee = makeAttempt()
        testee.countOneMore()
        let one = makeConversation(audience: ["1"])

        XCTAssertEqual(outcome(of: testee, in: [one]), .sent)
        XCTAssertEqual(outcome(of: testee, in: [one, one]), .sent)
        XCTAssertEqual(outcome(of: testee, in: [one, one, one]), .unclear)
    }

    func test_outcome_whenClockOfPhoneIsWrong_shouldUseTheOneOfTheServer() {
        let testee = makeAttempt(isAnswer: true)
        let conversation = APIConversation.make(messages: [makeMessage(at: -600)])

        XCTAssertEqual(testee.outcome(inAnswered: conversation, userID: testData.userID, serverClock: -601), .sent)
        XCTAssertEqual(testee.outcome(inAnswered: conversation, userID: testData.userID, serverClock: 0), .notSent)
    }

    // MARK: - New message

    func test_outcome_ofNewMessage() {
        let testee = makeAttempt(recipientIDs: ["1", "2"])

        XCTAssertEqual(outcome(of: testee, in: [makeConversation(audience: ["2", "1"])]), .sent)
        // Each of these is another message
        XCTAssertEqual(outcome(of: testee, in: [makeConversation(at: -60, audience: ["1", "2"])]), .notSent)
        XCTAssertEqual(outcome(of: testee, in: [makeConversation(subject: "other subject", audience: ["1", "2"])]), .notSent)
        XCTAssertEqual(outcome(of: testee, in: [makeConversation(body: "other text", audience: ["1", "2"])]), .notSent)
        XCTAssertEqual(outcome(of: testee, in: [makeConversation(audience: ["1", "2"], fileIDs: ["41"])]), .notSent)
        XCTAssertEqual(outcome(of: testee, in: [makeConversation(audience: ["1", "2"], forwardedIDs: ["42"])]), .notSent)
        XCTAssertEqual(outcome(of: testee, in: [makeConversation(audience: ["1", "2", "3"])]), .notSent)
        // Canvas can have left out one of the two
        XCTAssertEqual(outcome(of: testee, in: [makeConversation(audience: ["1"])]), .unclear)
    }

    func test_outcome_whenThePersonHasWrittenOnceMoreSince_shouldFindTheFirstMessage() {
        let conversation = APIConversation.make(
            subject: testData.subject,
            last_authored_message: "some later text",
            last_authored_message_at: testData.start.addingTimeInterval(60),
            message_count: 2,
            audience: ["1"],
            messages: [makeMessage(at: 60, body: "some later text"), makeMessage()]
        )

        XCTAssertEqual(outcome(of: makeAttempt(), in: [conversation]), .sent)
        XCTAssertEqual(outcome(of: makeAttempt(body: "other text"), in: [conversation]), .notSent)
    }

    func test_outcome_whenSameTextHasGoneToAnotherPerson_shouldBeNotSent() {
        let conversations = [makeConversation(audience: ["2"])]

        XCTAssertEqual(outcome(of: makeAttempt(recipientIDs: ["1"]), in: conversations), .notSent)
        XCTAssertEqual(outcome(of: makeAttempt(recipientIDs: ["1"], isBulk: true), in: conversations), .notSent)
    }

    func test_outcome_whenTextIsLong_shouldCompareAllOfIt() {
        let body = String(repeating: "abc ", count: 50)
        let testee = makeAttempt(body: body + "end 1")

        // Both look the same in the list
        XCTAssertEqual(outcome(of: testee, in: [makeConversation(body: body + "end 1", audience: ["1"])]), .sent)
        XCTAssertEqual(outcome(of: testee, in: [makeConversation(body: body + "end 2", audience: ["1"])]), .notSent)
    }

    func test_outcome_whenAReceiverIsAWholeGroup_shouldBeUnclear() {
        for isBulk in [true, false] {
            let testee = makeAttempt(recipientIDs: ["course_1_teachers"], isBulk: isBulk)

            XCTAssertEqual(outcome(of: testee, in: [makeConversation(audience: ["1"])]), .unclear)
            XCTAssertEqual(outcome(of: testee, in: []), .notSent)
        }
    }

    // MARK: - One message to each

    func test_outcome_whenEachReceiverGetsAMessage() {
        let testee = makeAttempt(recipientIDs: ["1", "2", "3"], isBulk: true)
        let some = [makeConversation(audience: ["1"]), makeConversation(audience: ["3"])]

        // WHEN only some have got it
        // THEN
        XCTAssertEqual(outcome(of: testee, in: some + [makeConversation(at: -60, audience: ["2"])]), .missing(recipientIDs: ["2"]))

        // WHEN the list can lack some
        // THEN
        XCTAssertEqual(outcome(of: testee, in: some, isComplete: false), .unclear)
        XCTAssertEqual(outcome(of: testee, in: [], isComplete: false), .unclear)

        // WHEN all have got it
        // THEN
        XCTAssertEqual(outcome(of: testee, in: some + [makeConversation(audience: ["2"])]), .sent)

        // WHEN the person who writes is one of the receivers
        // THEN
        XCTAssertEqual(outcome(of: makeAttempt(recipientIDs: ["1", "3", testData.userID], isBulk: true), in: some), .sent)
    }

    func test_isComplete() {
        let testee = makeAttempt()
        let new = makeConversation(audience: ["1"])
        let old = makeConversation(at: -60, audience: ["1"])

        XCTAssertEqual(testee.isComplete([new], limit: 2, serverClock: 0), true)
        XCTAssertEqual(testee.isComplete([new, new], limit: 2, serverClock: 0), false)
        XCTAssertEqual(testee.isComplete([new, old], limit: 2, serverClock: 0), true)
    }

    // MARK: - Private helpers

    /// The list first, and then what it finds in full, as the app does it.
    private func outcome(
        of testee: SendAttempt,
        in conversations: [APIConversation],
        isComplete: Bool = true
    ) -> SendAttempt.Outcome {
        testee.outcome(
            inNew: testee.candidates(in: conversations, userID: testData.userID, serverClock: 0),
            isComplete: isComplete,
            userID: testData.userID,
            serverClock: 0
        )
    }

    private func makeParameters(
        body: String = SendAttemptTests.testData.body,
        recipientIDs: [String] = ["1"],
        fileIDs: [String] = [],
        isBulk: Bool = false
    ) -> MessageParameters {
        .init(subject: testData.subject, body: body, recipientIDs: recipientIDs, attachmentIDs: fileIDs, bulkMessage: isBulk)
    }

    private func makeAttempt(
        body: String = SendAttemptTests.testData.body,
        recipientIDs: [String] = ["1"],
        fileIDs: [String] = [],
        isAnswer: Bool = false,
        isBulk: Bool = false,
        at seconds: TimeInterval = 0
    ) -> SendAttempt {
        .init(
            parameters: makeParameters(body: body, recipientIDs: recipientIDs, fileIDs: fileIDs, isBulk: isBulk),
            isAnswer: isAnswer,
            startedAt: testData.start.addingTimeInterval(seconds)
        )
    }

    private func counted(_ attempt: SendAttempt, _ other: SendAttempt) -> SendAttempt {
        var attempt = attempt
        attempt.countTwins(among: [other])
        return attempt
    }

    /// - parameters:
    ///   - messages: Equal ones, each with its ID and the seconds after the start.
    private func search(_ testee: SendAttempt, in messages: [(id: String, seconds: TimeInterval)]) -> (outcome: SendAttempt.Outcome, messageIDs: [String]) {
        let messages = messages.map { message in
            APIConversationMessage.make(
                id: message.id,
                created_at: testData.start.addingTimeInterval(message.seconds),
                body: testData.body,
                author_id: testData.userID,
                attachments: [],
                participating_user_ids: [ID(testData.userID), "1"]
            )
        }
        return testee.search(inAnswered: .make(messages: messages), userID: testData.userID, serverClock: 0)
    }

    private func makeMessage(
        at seconds: TimeInterval = 1,
        body: String = SendAttemptTests.testData.body,
        authorID: String = SendAttemptTests.testData.userID,
        fileIDs: [String] = [],
        receivers: [String] = ["1"],
        forwardedIDs: [String] = []
    ) -> APIConversationMessage {
        .make(
            created_at: testData.start.addingTimeInterval(seconds),
            body: body,
            author_id: authorID,
            attachments: fileIDs.map { .make(id: ID($0)) },
            forwarded_messages: forwardedIDs.map { .make(id: $0) },
            participating_user_ids: ([authorID] + receivers).map { ID($0) }
        )
    }

    private func makeConversation(
        at seconds: TimeInterval = 1,
        subject: String = SendAttemptTests.testData.subject,
        body: String = SendAttemptTests.testData.body,
        audience: [String],
        fileIDs: [String] = [],
        forwardedIDs: [String] = []
    ) -> APIConversation {
        .make(
            subject: subject,
            last_authored_message: body.count > 100 ? String(body.prefix(97)) + "..." : body,
            last_authored_message_at: testData.start.addingTimeInterval(seconds),
            audience: audience,
            messages: [makeMessage(at: seconds, body: body, fileIDs: fileIDs, forwardedIDs: forwardedIDs)]
        )
    }
}
