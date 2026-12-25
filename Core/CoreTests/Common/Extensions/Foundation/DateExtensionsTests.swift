//
// This file is part of Canvas.
// Copyright (C) 2017-present  Instructure, Inc.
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

import TestsFoundation
import XCTest
@testable import Core

class DateExtensionsTests: XCTestCase {

    override func setUp() {
        super.setUp()
        Cal.mockCalendar(Calendar(identifier: .gregorian), timeZone: TimeZone(abbreviation: "MDT")!)
    }

    override func tearDown() {
        Cal.reset()
        super.tearDown()
    }

    func testIsoString() {
        XCTAssertEqual(Date(timeIntervalSince1970: 0).isoString(), "1970-01-01T00:00:00Z")
    }

    func testFromISOString() {
        XCTAssertEqual(Date(fromISOString: "bad wolf"), nil)
        XCTAssertEqual(Date(fromISOString: "1970-01-01T00:00:00Z"), Date(timeIntervalSince1970: 0))
    }

    func testPlusYears() {
        let a = Date(fromISOString: "2019-12-25T14:24:37Z")!
        let b = Date(fromISOString: "2020-12-25T14:24:37Z")!
        let c = Date(fromISOString: "2018-12-25T14:24:37Z")!
        XCTAssertEqual(a.addYears(1), b)
        XCTAssertEqual(a.addYears(-1), c)
    }

    func testPlusMonths() {
        let a = Date(fromISOString: "2019-08-25T14:24:37Z")!
        let b = Date(fromISOString: "2019-09-25T14:24:37Z")!
        let c = Date(fromISOString: "2019-07-25T14:24:37Z")!
        XCTAssertEqual(a.addMonths(1), b)
        XCTAssertEqual(a.addMonths(-1), c)
    }

    func testPlusDays() {
        let a = Date(fromISOString: "2019-12-25T14:24:37Z")!
        let b = Date(fromISOString: "2019-12-26T14:24:37Z")!
        let c = Date(fromISOString: "2019-12-24T14:24:37Z")!
        XCTAssertEqual(a.addDays(1), b)
        XCTAssertEqual(a.addDays(-1), c)
    }

    func testPlusMinutes() {
        let a = Date(fromISOString: "2019-12-25T14:24:37Z")!
        let b = Date(fromISOString: "2019-12-25T14:25:37Z")!
        let c = Date(fromISOString: "2019-12-25T14:23:37Z")!
        XCTAssertEqual(a.addMinutes(1), b)
        XCTAssertEqual(a.addMinutes(-1), c)
    }

    // The dates of these tests are made in the time zone of the Mac, because a day starts at another moment in each zone.

    func testStartOfMonth() {
        let a = Date.make(year: 2019, month: 12, day: 25, hour: 14, minute: 24, second: 37)
        XCTAssertEqual(a.startOfMonth(), Date.make(year: 2019, month: 12, day: 1))
    }

    func testEndOfMonth() {
        let a = Date.make(year: 2019, month: 12, day: 25, hour: 14, minute: 24, second: 37)
        XCTAssertEqual(a.endOfMonth(), Date.make(year: 2019, month: 12, day: 31))
    }

    func testStartOfWeek() {
        let a = Date.make(year: 2019, month: 12, day: 25, hour: 14, minute: 24, second: 37)
        XCTAssertEqual(a.startOfWeek(), firstDayOfChristmasWeek)
    }

    func testEndOfWeek() {
        let a = Date.make(year: 2019, month: 12, day: 25, hour: 14, minute: 24, second: 37)
        XCTAssertEqual(a.endOfWeek(), firstDayOfChristmasWeek.addDays(7))
    }

    /// The week of Wednesday 25 December 2019. In the US it starts on Sunday the 22nd, and in Sweden on Monday the 23rd.
    private var firstDayOfChristmasWeek: Date {
        let sunday = 22
        let wednesday = 4
        let firstWeekday = Cal.currentCalendar.firstWeekday
        return Date.make(year: 2019, month: 12, day: sunday + firstWeekday - 1 - (firstWeekday > wednesday ? 7 : 0))
    }

    func testStartOfDay() {
        let a = Date.make(year: 2020, month: 2, day: 20, hour: 23, minute: 59, second: 59)
        XCTAssertEqual(a.startOfDay(), Date.make(year: 2020, month: 2, day: 20))
    }

    func testAddSeconds() {
        let a = Date(fromISOString: "2020-02-21T06:59:59Z")!
        let b = Date(fromISOString: "2020-02-21T07:00:00Z")!
        let c = Date(fromISOString: "2020-02-21T06:59:58Z")!
        XCTAssertEqual(a.addSeconds(1), b)
        XCTAssertEqual(a.addSeconds(-1), c)
    }

    func testDateOnlyString() {
        XCTAssertEqual(DateComponents(calendar: .current, timeZone: .current, year: 2000, month: 12, day: 25).date?.dateOnlyString, "Dec 25, 2000")
    }

    func testTimeOnlyString() {
        XCTAssertEqual(Date.make(calendar: .current, year: 2000, month: 12, day: 25, hour: 11, minute: 45).timeOnlyString, "11:45 AM")
    }

    func testRelativeDateOnlyString() {
        XCTAssertEqual(DateComponents(calendar: .current, timeZone: .current, year: 2000, month: 12, day: 25).date?.relativeDateOnlyString, "Dec 25, 2000")
        XCTAssertEqual(Date.now.relativeDateOnlyString, "Today")
    }

    func testDateTimeString() {
        XCTAssertEqual(DateComponents(calendar: .current, timeZone: .current, year: 2000, month: 12, day: 25, hour: 11, minute: 45).date?.dateTimeString, "Dec 25, 2000 at 11:45 AM")
    }

    func testRelativeDateTimeString() {
        XCTAssertEqual(DateComponents(calendar: .current, timeZone: .current, year: 2000, month: 12, day: 25, hour: 11, minute: 45).date?.relativeDateTimeString.contains("Dec 25, 2000"), true)
        XCTAssertEqual(Date().relativeDateTimeString.contains("Today"), true)
    }

    func testWeekdayFormatting() {
        let date = Date(fromISOString: "2021-08-07T12:00:00Z")!
        XCTAssertEqual(date.weekdayName, "Saturday")
    }

    func testWeekdayAbbreviatedFormatting() {
        let date = Date(fromISOString: "2021-08-07T12:00:00Z")!
        XCTAssertEqual(date.weekdayNameAbbreviated, "Sat")
    }

    func testMonthAbbreviatedFormatting() {
        let date = Date(fromISOString: "2021-08-07T12:00:00Z")!
        XCTAssertEqual(date.monthNameAbbreviated, "Aug")
    }

    func testDayInMonthFormatting() {
        let date = Date(fromISOString: "2021-08-07T12:00:00Z")!
        XCTAssertEqual(date.dayInMonth, "August 7")
    }

    func testDayFormatting() {
        let date = Date(fromISOString: "2021-08-07T12:00:00Z")!
        XCTAssertEqual(date.dayString, "7")
    }

    func testShortDayMonthFormatting() {
        let date = Date(fromISOString: "2021-08-07T12:00:00Z")!
        XCTAssertEqual(date.shortDayMonth, "Aug 7")
    }

    func test_shortDateTimeString_shouldHaveYearOnlyForAnotherYear() {
        Clock.mockNow(Date.make(year: 2025, month: 9, day: 15))
        defer { Clock.reset() }

        let thisYear = Date.make(year: 2025, month: 12, day: 13, hour: 10).shortDateTimeString
        XCTAssertContains(thisYear, "Sat")
        XCTAssertContains(thisYear, "Dec 13")
        XCTAssertEqual(thisYear.contains("2025"), false)

        let nextYear = Date.make(year: 2026, month: 1, day: 10, hour: 10).shortDateTimeString
        XCTAssertContains(nextYear, "2026")
    }

    func testAddWeeks() {
        let a = Date(fromISOString: "2019-12-25T14:24:37Z")!
        let b = Date(fromISOString: "2020-01-01T14:24:37Z")!
        let c = Date(fromISOString: "2019-12-18T14:24:37Z")!
        XCTAssertEqual(a.addWeeks(1), b)
        XCTAssertEqual(a.addWeeks(-1), c)
    }

    func testIsToday() {
        XCTAssertEqual(Date.now.isToday, true)
        XCTAssertEqual(Date(fromISOString: "2000-01-01T00:00:00Z")!.isToday, false)
    }

    func testIsInSameDay() {
        let morning = Date(fromISOString: "2021-08-07T09:00:00Z")!
        let evening = Date(fromISOString: "2021-08-07T21:00:00Z")!
        let nextDay = Date(fromISOString: "2021-08-08T09:00:00Z")!

        XCTAssertEqual(morning.isInSameDay(as: evening), true)
        XCTAssertEqual(morning.isInSameDay(as: nextDay), false)
    }

    func testIsCurrentYear() {
        XCTAssertEqual(Date.now.isCurrentYear, true)
        XCTAssertEqual(Date(fromISOString: "2000-06-15T12:00:00Z")!.isCurrentYear, false)
    }

    func testDayDifference() {
        let base = Date(fromISOString: "2021-08-07T12:00:00Z")!
        let threeDaysLater = Date(fromISOString: "2021-08-10T12:00:00Z")!
        let twoDaysBefore = Date(fromISOString: "2021-08-05T12:00:00Z")!

        XCTAssertEqual(threeDaysLater.dayDifference(from: base), 3)
        XCTAssertEqual(twoDaysBefore.dayDifference(from: base), -2)
        XCTAssertEqual(base.dayDifference(from: base), 0)
    }
}
