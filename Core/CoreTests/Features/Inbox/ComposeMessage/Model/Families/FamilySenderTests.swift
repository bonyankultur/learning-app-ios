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

import Combine
import CombineSchedulers
@testable import Core
import TestsFoundation
import XCTest

final class FamilySenderTests: CoreTestCase {

    private static let refusal = NSError.instructureError("some error", code: HttpError.badRequest)

    /// What the server does with the message to each receiver. The default is that it takes it.
    private var errors: [String: Error] = [:]
    /// What it says when the app asks. The default is that the message is not there.
    private var outcomes: [String: SendAttempt.Outcome] = [:]
    private var isServerAway = false
    private var isAllowed = true
    private var stopAfter: Int?
    private var sent: [String] = []
    private var saved: [[MessageDelivery]] = []
    private var outcome: FamilySender.Outcome?

    override func setUp() {
        super.setUp()
        errors = [:]
        outcomes = [:]
        isServerAway = false
        isAllowed = true
        stopAfter = nil
        sent = []
        saved = []
        outcome = nil
    }

    override func tearDown() {
        Clock.reset()
        super.tearDown()
    }

    func test_send_shouldGiveEachFamilyAMessageOfItsOwn() {
        run(makeDeliveries("1", "2", "3"))

        XCTAssertEqual(sent, ["1", "2", "3"])
        XCTAssertEqual(outcome, .all)
        XCTAssertEqual(saved.last?.map(\.state), [.sent, .sent, .sent])
        // The draft knows of each send before it goes out
        XCTAssertEqual(saved.first?.map(\.state), [.open, .waiting, .waiting])
    }

    func test_send_toAGroup_shouldBelongToItsCourse() {
        let target = MessageTarget(name: "name 1", receiverIDs: ["1"], isFamily: true, course: .course("42"))

        let deliveries = run([MessageDelivery(target: target)])

        XCTAssertEqual(deliveries.first?.attempt?.parameters.context, .course("42"))
    }

    func test_refusal_shouldNotStopTheOthers() {
        errors = ["2": Self.refusal]

        // WHEN
        let deliveries = run(makeDeliveries("1", "2", "3"))
        // THEN
        XCTAssertEqual(sent, ["1", "2", "3"])
        XCTAssertEqual(outcome, .notAll(names: ["name 2"]))
        XCTAssertEqual(deliveries.map(\.state), [.sent, .waiting, .sent])

        // WHEN the person tries again
        errors = [:]
        run(deliveries)
        // THEN only the missing one goes out
        XCTAssertEqual(sent, ["1", "2", "3", "2"])
        XCTAssertEqual(outcome, .all)
    }

    func test_noAnswer_whenTheServerHasIt_shouldGoOn() {
        errors = ["2": URLError(.timedOut)]
        outcomes = ["2": .sent]

        run(makeDeliveries("1", "2", "3"))

        XCTAssertEqual(sent, ["1", "2", "3"])
        XCTAssertEqual(outcome, .all)
    }

    func test_noAnswer_whenTheServerDoesNotHaveIt_shouldStopAndNotSendItTwoTimes() {
        errors = ["2": URLError(.timedOut)]

        // WHEN
        var deliveries = run(makeDeliveries("1", "2", "3"))
        // THEN
        XCTAssertEqual(sent, ["1", "2"])
        XCTAssertEqual(outcome, .notAll(names: ["name 2", "name 3"]))

        // WHEN the person tries again at once: the second one can still arrive
        errors = [:]
        deliveries = run(deliveries)
        // THEN
        XCTAssertEqual(sent, ["1", "2", "3"])
        XCTAssertEqual(outcome, .onlyOpenOnes)

        // WHEN the person does not want to wait
        deliveries = run(deliveries, isAnyway: true)
        // THEN
        XCTAssertEqual(sent, ["1", "2", "3", "2"])
        XCTAssertEqual(outcome, .all)
        XCTAssertEqual(deliveries[1].attempt?.sendCount, 2)
    }

    func test_noAnswer_whenItCanNotArriveAnyMore_shouldSendItAgain() {
        errors = ["1": URLError(.timedOut)]
        let deliveries = run(makeDeliveries("1", "2"))
        errors = [:]
        Clock.mockNow(Date().addingTimeInterval(MessageDraft.waitingTime + 1))

        run(deliveries)

        XCTAssertEqual(sent, ["1", "1", "2"])
        XCTAssertEqual(outcome, .all)
    }

    func test_noAnswer_whenItIsNotClear_shouldNeverSendItByItself() {
        errors = ["1": URLError(.timedOut)]
        outcomes = ["1": .unclear]
        let deliveries = run(makeDeliveries("1"))
        Clock.mockNow(Date().addingTimeInterval(MessageDraft.waitingTime + 1))

        run(deliveries)

        XCTAssertEqual(sent, ["1"])
        XCTAssertEqual(outcome, .onlyOpenOnes)
    }

    func test_serverError_whenOneFamilyDoesNotHaveIt_shouldGoOnWithTheOthers() {
        errors = ["2": Self.makeAnswer(500)]

        // WHEN
        let deliveries = run(makeDeliveries("1", "2", "3"))
        // THEN
        XCTAssertEqual(sent, ["1", "2", "3"])
        XCTAssertEqual(outcome, .notAll(names: ["name 2"]))
        XCTAssertEqual(deliveries.map(\.state), [.sent, .waiting, .sent])
        XCTAssertEqual(deliveries.map(\.canStillArrive), [false, false, false])

        // WHEN the person tries again at once
        errors = [:]
        run(deliveries)
        // THEN
        XCTAssertEqual(sent, ["1", "2", "3", "2"])
        XCTAssertEqual(outcome, .all)
    }

    func test_serverError_whenTheServerHasIt_shouldNotSendItAgain() {
        errors = ["2": Self.makeAnswer(500)]
        outcomes = ["2": .sent]

        run(makeDeliveries("1", "2", "3"))

        XCTAssertEqual(sent, ["1", "2", "3"])
        XCTAssertEqual(outcome, .all)
    }

    func test_serverError_whenItIsNotClear_shouldWaitAsAlways() {
        errors = ["2": Self.makeAnswer(500)]
        outcomes = ["2": .unclear]

        let deliveries = run(makeDeliveries("1", "2", "3"))

        XCTAssertEqual(sent, ["1", "2"])
        XCTAssertEqual(deliveries.map(\.state), [.sent, .open, .waiting])
    }

    func test_serverError_fromAComputerOnTheWay_shouldWaitAsAlways() {
        errors = ["2": Self.makeAnswer(503)]

        let deliveries = run(makeDeliveries("1", "2", "3"))

        XCTAssertEqual(sent, ["1", "2"])
        XCTAssertEqual(deliveries.map(\.state), [.sent, .open, .waiting])
    }

    func test_noNetwork_shouldStopAndLoseNothing() {
        errors = ["2": URLError(.cannotFindHost)]

        let deliveries = run(makeDeliveries("1", "2", "3"))

        XCTAssertEqual(sent, ["1", "2"])
        XCTAssertEqual(outcome, .notAll(names: ["name 2", "name 3"]))
        // The second one never left the phone
        XCTAssertEqual(deliveries.map(\.canBeOnServer), [true, false, false])
    }

    func test_sendAnyway_withoutANetwork_shouldStillAskTheNextTime() {
        errors = ["1": URLError(.timedOut)]
        var deliveries = run(makeDeliveries("1"))

        // WHEN the person sends it anyway, and there is no network
        isServerAway = true
        errors = ["1": URLError(.cannotFindHost)]
        deliveries = run(deliveries, isAnyway: true)
        // THEN
        XCTAssertEqual(outcome, .notAll(names: ["name 1"]))

        // WHEN the first one has arrived in the meantime
        isServerAway = false
        errors = [:]
        outcomes = ["1": .sent]
        sent = []
        run(deliveries)
        // THEN
        XCTAssertEqual(sent, [])
        XCTAssertEqual(outcome, .all)
    }

    func test_start_whenTheServerDoesNotAnswerTheQuestion_shouldSendNothing() {
        errors = ["1": URLError(.timedOut)]
        let deliveries = run(makeDeliveries("1", "2"))
        isServerAway = true
        sent = []

        run(deliveries)

        XCTAssertEqual(sent, [])
        XCTAssertEqual(outcome, .notAll(names: ["name 1", "name 2"]))
    }

    func test_send_whenAnotherAccountIsTheCurrentOne_shouldStop() {
        isAllowed = false

        run(makeDeliveries("1", "2"))

        XCTAssertEqual(sent, [])
        XCTAssertEqual(outcome, .notAll(names: ["name 1", "name 2"]))
    }

    func test_stop_shouldSendNothingMore() {
        stopAfter = 1

        run(makeDeliveries("1", "2", "3"))

        XCTAssertEqual(sent, ["1"])
        XCTAssertNil(outcome)
    }

    // MARK: - Line after the send

    func test_textOfSuccess_whenItWentToMany_shouldSayWhereItIs() {
        let deliveries = (1...25).map { MessageDelivery(target: MessageTarget(name: "name \($0)", receiverIDs: ["\($0)"], isFamily: true)) }

        XCTAssertEqual(FamilySender.textOfSuccess(Array(deliveries.prefix(1))), "The message was sent to 1 student")
        XCTAssertEqual(FamilySender.textOfSuccess(Array(deliveries.prefix(3))), "The message was sent to 3 students")
        XCTAssertEqual(FamilySender.textOfSuccess(deliveries), "The message was sent to 25 students. You can find it under Sent.")
        XCTAssertEqual(FamilySender.textOfSuccess([], conversationCount: 4), "Message sent. You can find it under Sent.")
    }

    func test_textOfSuccess_shouldNameOnlyThoseWhoGotIt() {
        let family = { (pupilID: String, guardianIDs: [String]) in
            let guardians = guardianIDs.map { Recipient(id: $0, name: "guardian \($0)", avatarURL: nil) }
            return MessageTarget(name: "name \(pupilID)", receiverIDs: [pupilID] + guardianIDs, isFamily: true, guardians: guardians)
        }
        let text = { (targets: [MessageTarget]) in FamilySender.textOfSuccess(targets, conversationCount: 1) }

        XCTAssertEqual(text([family("1", [])]), "The message was sent to 1 student")
        XCTAssertEqual(text([family("1", ["4", "5"])]), "The message was sent to 1 student and 2 guardians")
        // The guardian 4 has two children
        XCTAssertEqual(text([family("1", ["4", "5"]), family("2", ["4"]), family("3", [])]), "The message was sent to 3 students and 2 guardians")

        let guardians = ["4", "5"].map { Recipient(id: $0, name: "guardian \($0)", avatarURL: nil) }
        XCTAssertEqual(
            text([MessageTarget(name: "", receiverIDs: ["4", "5"], isFamily: false, guardians: guardians)]),
            "The message was sent to 2 guardians"
        )
        XCTAssertEqual(text([MessageTarget(name: "Teachers", receiverIDs: ["8", "9"], isFamily: false)]), "Message sent")
        // A draft of an older version has no names
        XCTAssertEqual(
            text([MessageTarget(name: "name 1", receiverIDs: ["1", "4"], isFamily: true)]),
            "The message was sent to 1 student and 1 guardians"
        )
    }

    // MARK: - Private helpers

    @discardableResult
    private func run(_ deliveries: [MessageDelivery], isAnyway: Bool = false) -> [MessageDelivery] {
        let testee = FamilySender(
            deliveries: deliveries,
            parameters: .init(subject: "some subject", body: "some text", recipientIDs: [], bulkMessage: false),
            scheduler: .immediate,
            send: { [weak self] parameters in
                let id = parameters.recipientIDs[0]
                self?.sent.append(id)
                let error = self?.errors[id]
                return Future { $0(error.map { .failure($0) } ?? .success(nil)) }
            },
            ask: { [weak self] attempts in
                guard let self, !isServerAway else { return Fail(error: URLError(.timedOut)).eraseToAnyPublisher() }
                return Just(attempts.map { self.outcomes[$0.parameters.recipientIDs[0]] ?? .notSent })
                    .setFailureType(to: Error.self)
                    .eraseToAnyPublisher()
            },
            isAllowed: { [weak self] in self?.isAllowed ?? false }
        )
        testee.report(
            didChange: { [weak self] in
                self?.saved.append($0)
                if $0.filter({ $0.state == .sent }).count == self?.stopAfter { testee.stop() }
            },
            didEnd: { [weak self] in self?.outcome = $0 }
        )
        testee.start(isAnyway: isAnyway)
        return testee.deliveries
    }

    private static func makeAnswer(_ status: Int) -> NSError {
        .refused("some error", by: HTTPURLResponse(url: .make(), statusCode: status, httpVersion: nil, headerFields: nil))
    }

    private func makeDeliveries(_ ids: String...) -> [MessageDelivery] {
        ids.map { MessageDelivery(target: MessageTarget(name: "name \($0)", receiverIDs: [$0], isFamily: true)) }
    }
}
