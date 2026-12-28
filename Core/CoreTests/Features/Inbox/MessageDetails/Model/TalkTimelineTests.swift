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

final class TalkTimelineTests: CoreTestCase {

    private static let testData = (
        me: "7",
        person: "20",
        person2: "30",
        now: Date.make(year: 2025, month: 9, day: 15, hour: 12)
    )
    private lazy var testData = Self.testData

    override func setUp() {
        super.setUp()
        Clock.mockNow(testData.now)
    }

    override func tearDown() {
        Clock.reset()
        super.tearDown()
    }

    // MARK: - Order

    func test_bubbles_shouldHaveTheNewestLast() {
        let date = testData.now
        // The server gives the newest one first, and two can have the same second
        let testee = makeTimeline([
            makeMessage("4", by: "20", date),
            makeMessage("3", by: "20", date.addingTimeInterval(-60)),
            makeMessage("2", by: "20", date.addingTimeInterval(-60)),
            makeMessage("1", by: "20", date.addingTimeInterval(-90))
        ])

        XCTAssertEqual(testee.days.flatMap(\.bubbles).map(\.id), ["1", "2", "3", "4"])
    }

    func test_days_whenThereIsNoMessage_shouldBeEmpty() {
        XCTAssertEqual(makeTimeline([]).days, [])
    }

    // MARK: - Days

    func test_days_shouldHaveATitleEach() {
        let earlier = Date.make(year: 2025, month: 3, day: 4, hour: 9)
        let otherYear = Date.make(year: 2024, month: 3, day: 4, hour: 9)
        let yesterday = Date.make(year: 2025, month: 9, day: 14, hour: 23)
        let testee = makeTimeline([
            makeMessage("5", by: "20", testData.now),
            makeMessage("4", by: "20", yesterday),
            makeMessage("3", by: "20", earlier),
            makeMessage("2", by: "20", otherYear),
            makeMessage("1", by: "20", nil)
        ])

        XCTAssertEqual(testee.days.map { $0.bubbles.map(\.id) }, [["1"], ["2"], ["3"], ["4"], ["5"]])
        XCTAssertEqual(testee.days.map(\.title).prefix(3), ["", otherYear.dateOnlyString, earlier.dayInMonth])
        let title = testee.days[3].title
        XCTAssertEqual(title.lowercased(), yesterday.relativeDateOnlyString.lowercased())
        XCTAssertEqual(title.first?.isUppercase, true)
    }

    // MARK: - Times

    func test_time_shouldStandBelowTheLastOneOfAGroup() {
        let date = testData.now
        let testee = makeTimeline([
            makeMessage("5", by: "7", date),
            // More than five minutes later
            makeMessage("4", by: "20", date.addingTimeInterval(-60)),
            makeMessage("3", by: "20", date.addingTimeInterval(-600)),
            makeMessage("2", by: "20", date.addingTimeInterval(-700)),
            makeMessage("1", by: "20", date.addingTimeInterval(-800))
        ])

        XCTAssertEqual(times(in: testee), [
            nil, nil, date.addingTimeInterval(-600).timeOnlyString, date.addingTimeInterval(-60).timeOnlyString, date.timeOnlyString
        ])
    }

    func test_time_overMidnight_shouldStandOnBothDays() {
        let midnight = Date.make(year: 2025, month: 9, day: 15)
        let testee = makeTimeline([makeMessage("2", by: "20", midnight.addingTimeInterval(30)), makeMessage("1", by: "20", midnight.addingTimeInterval(-30))])

        XCTAssertEqual(testee.days.count, 2)
        XCTAssertEqual(times(in: testee), [midnight.addingTimeInterval(-30).timeOnlyString, midnight.addingTimeInterval(30).timeOnlyString])
    }

    // MARK: - Writers

    func test_writerID_shouldStandAboveTheFirstBubbleOfAnotherPerson() {
        let messages = [
            makeMessage("5", by: "30", testData.now),
            makeMessage("4", by: "7", testData.now.addingTimeInterval(-10)),
            makeMessage("3", by: "30", testData.now.addingTimeInterval(-20)),
            makeMessage("2", by: "20", testData.now.addingTimeInterval(-30)),
            makeMessage("1", by: "20", testData.now.addingTimeInterval(-40))
        ]

        var testee = makeTimeline(messages)
        XCTAssertEqual(testee.days.flatMap(\.bubbles).map(\.writerID), ["20", nil, "30", nil, "30"])
        XCTAssertEqual(testee.days.flatMap(\.bubbles).map(\.isOwn), [false, false, false, true, false])

        // WHEN only two people talk
        testee = makeTimeline(messages.filter { $0.writerID != "30" }, people: ["20"])
        // THEN
        XCTAssertEqual(testee.days.flatMap(\.bubbles).map(\.writerID), [nil, nil, nil])
    }

    // MARK: - Not to all

    func test_onlyTo_shouldNameThePeopleIfSomebodyWasLeftOut() {
        let onlyTo = { (writer: String, receivers: [String]) in
            let message = TalkTimeline.Message(id: "1", writerID: writer, date: self.testData.now, receiverIDs: receivers)
            return self.makeTimeline([message]).days.first?.bubbles.first?.onlyTo
        }

        XCTAssertEqual(onlyTo("7", ["20", "30"]), nil)
        XCTAssertEqual(onlyTo("7", ["30"]), ["30"])
        XCTAssertEqual(onlyTo("20", ["7", "30"]), nil)
        XCTAssertEqual(onlyTo("20", ["7"]), ["7"])
        // Somebody who has left the conversation got it too
        XCTAssertEqual(onlyTo("7", ["20", "30", "99"]), nil)
        // The server did not say who got it
        XCTAssertEqual(onlyTo("7", []), nil)
    }

    // MARK: - Private helpers

    private func makeTimeline(_ messages: [TalkTimeline.Message], people: Set<String> = ["20", "30"]) -> TalkTimeline {
        TalkTimeline(messages: messages, personIDs: people, myID: testData.me)
    }

    private func makeMessage(_ id: String, by writerID: String, _ date: Date?) -> TalkTimeline.Message {
        .init(id: id, writerID: writerID, date: date, receiverIDs: [])
    }

    private func times(in testee: TalkTimeline) -> [String?] {
        testee.days.flatMap(\.bubbles).map(\.time)
    }
}
