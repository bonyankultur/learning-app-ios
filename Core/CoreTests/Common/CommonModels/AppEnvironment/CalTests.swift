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

final class CalTests: XCTestCase {

    private static let testData = (
        unitedStates: Locale(identifier: "en_US"),
        sweden: Locale(identifier: "sv_SE"),
        saudiArabia: Locale(identifier: "ar_SA")
    )
    private lazy var testData = Self.testData

    override func tearDown() {
        Cal.reset()
        super.tearDown()
    }

    func test_currentCalendar_shouldBeThatOfTheDeviceWithWeeksFromMonday() {
        XCTAssertEqual(Cal.currentCalendar.firstWeekday, 2)
        XCTAssertEqual(Cal.currentCalendar.minimumDaysInFirstWeek, 4)
        XCTAssertEqual(Cal.currentCalendar.identifier, Calendar.current.identifier)
        XCTAssertEqual(Cal.currentCalendar.locale, Calendar.current.locale)
        XCTAssertEqual(Cal.currentCalendar.timeZone, Calendar.current.timeZone)
    }

    func test_startingOnMonday_whateverTheRegionIs_shouldHaveTheSameWeeks() {
        for locale in [testData.unitedStates, testData.sweden] {
            let testee = makeCalendar(.gregorian, locale)
            let friday = Date.make(calendar: testee, year: 2027, month: 1, day: 1)

            XCTAssertEqual(testee.firstWeekday, 2, locale.identifier)
            XCTAssertEqual(testee.component(.weekOfYear, from: friday), 53, locale.identifier)
            XCTAssertEqual(testee.component(.yearForWeekOfYear, from: friday), 2026, locale.identifier)
        }
    }

    /// All that asks for whole weeks counts on this: no day is in two weeks, and none is in no week.
    func test_weeks_aroundNewYear_shouldFollowEachOtherWithoutAGap() {
        for (kind, locale) in [
            (.gregorian, testData.unitedStates), (.gregorian, testData.sweden), (.islamicUmmAlQura, testData.saudiArabia)
        ] as [(Calendar.Identifier, Locale)] {
            let calendar = makeCalendar(kind, locale)
            Cal.mockCalendar(calendar, timeZone: calendar.timeZone)
            let name = "\(kind) \(locale.identifier)"
            let first = Date.make(calendar: makeCalendar(.gregorian, locale), year: 2026, month: 12, day: 14, hour: 12)

            for day in (0..<35).map({ first.addDays($0) }) {
                let start = day.startOfWeek()
                XCTAssertEqual(calendar.component(.weekday, from: start), 2, name)
                XCTAssertEqual(start, start.startOfDay(), name)
                XCTAssertEqual((0..<7).contains(day.startOfDay().dayDifference(from: start)), true, name)
                XCTAssertEqual(day.endOfWeek(), start.addDays(7), name)
                XCTAssertEqual(day.endOfWeek().startOfWeek(), day.endOfWeek(), name)
            }
        }
    }

    // MARK: - Private helpers

    private func makeCalendar(_ kind: Calendar.Identifier, _ locale: Locale) -> Calendar {
        var calendar = Calendar(identifier: kind)
        calendar.locale = locale
        return calendar.startingOnMonday
    }
}
