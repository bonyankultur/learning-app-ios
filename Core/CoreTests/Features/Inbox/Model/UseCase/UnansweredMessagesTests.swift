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

final class UnansweredMessagesTests: XCTestCase {

    private static let testData = (
        date: Date.make(year: 2025, month: 9, day: 15, hour: 12),
        subject: "some subject",
        text: "some text"
    )
    private lazy var testData = Self.testData

    func test_forAll_shouldHaveOnlyMessagesWithoutAnAnswer() {
        XCTAssertEqual(ids([make("1"), make("2", text: "other text", isAnswered: true)]), ["1"])
        XCTAssertEqual(ids([]), [])
    }

    func test_forAll_whenOneSendWentToMany_shouldLeaveItOut() {
        // WHEN it went to three
        var sent = (1...3).map { make("\($0)", after: Double($0)) }
        // THEN
        XCTAssertEqual(ids(sent), ["1", "2", "3"])

        // WHEN it went to four
        sent.append(make("4", after: 4))
        // THEN
        XCTAssertEqual(ids(sent), [])

        // WHEN there is another message beside it
        sent.append(make("5", text: "other text"))
        // THEN
        XCTAssertEqual(ids(sent), ["5"])
    }

    func test_forAll_whenSomeOfManyHaveAnswered_shouldStillBeOneOfMany() {
        let sent = (1...5).map { make("\($0)", isAnswered: $0 < 4) }

        XCTAssertEqual(ids(sent), [])
    }

    func test_forAll_shouldKnowOneSendByItsTextAndTime() {
        // Each of these is another send
        XCTAssertEqual(ids((1...4).map { make("\($0)", subject: "subject \($0)") }).count, 4)
        XCTAssertEqual(ids((1...4).map { make("\($0)", text: "text \($0)") }).count, 4)
        XCTAssertEqual(ids((1...4).map { make("\($0)", after: Double($0) * 601) }).count, 4)
        // A slow one to many people takes longer than ten minutes in all
        XCTAssertEqual(ids((1...4).map { make("\($0)", after: Double($0) * 599) }).count, 0)
    }

    func test_forAll_whenTheListEndsInTheMiddleOfASend_shouldLeaveItOut() {
        let sent = [make("1", text: "other text", after: 5000), make("2"), make("3")]

        XCTAssertEqual(ids(sent, isComplete: true), ["1", "2", "3"])
        XCTAssertEqual(ids(sent, isComplete: false), ["1"])
    }

    // MARK: - Private helpers

    private func ids(_ sent: [APIConversation], isComplete: Bool = true) -> [String] {
        UnansweredMessages.forAll(in: sent, isComplete: isComplete).map(\.id.value).sorted()
    }

    private func make(
        _ id: String,
        subject: String = UnansweredMessagesTests.testData.subject,
        text: String = UnansweredMessagesTests.testData.text,
        after seconds: TimeInterval = 0,
        isAnswered: Bool = false
    ) -> APIConversation {
        .make(
            id: id,
            subject: subject,
            last_message: isAnswered ? "some answer" : nil,
            last_message_at: isAnswered ? testData.date : nil,
            last_authored_message: text,
            last_authored_message_at: testData.date.addingTimeInterval(seconds)
        )
    }
}
