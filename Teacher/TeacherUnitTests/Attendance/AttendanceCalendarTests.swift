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
import Foundation
@testable import Teacher
import TestsFoundation
import UIKit
import XCTest

/// What the calendar asks. How it looks can only be seen by hand.
final class AttendanceCalendarTests: TeacherTestCase {

    private static let testData = (
        lesson: AttendanceDay(year: 2027, month: 1, day: 17),
        noLesson: AttendanceDay(year: 2027, month: 1, day: 18),
        today: AttendanceDay(year: 2027, month: 1, day: 24),
        tomorrow: AttendanceDay(year: 2027, month: 1, day: 25)
    )
    private lazy var testData = Self.testData

    private var testee: AttendanceCalendar.Coordinator!
    private var selection: UICalendarSelectionSingleDate!
    private var chosen: [AttendanceDay] = []

    override func setUp() {
        super.setUp()
        chosen = []
        testee = .init(makeCalendar(chosenDay: testData.today))
        selection = .init(delegate: testee)
    }

    override func tearDown() {
        testee = nil
        selection = nil
        super.tearDown()
    }

    func test_canSelectDate_shouldBeOnlyTheActiveDaysAndTheOpenOne() {
        XCTAssertEqual(testee.dateSelection(selection, canSelectDate: testData.lesson.components), true)
        XCTAssertEqual(testee.dateSelection(selection, canSelectDate: testData.noLesson.components), false)
        XCTAssertEqual(testee.dateSelection(selection, canSelectDate: testData.today.components), true)
        XCTAssertEqual(testee.dateSelection(selection, canSelectDate: nil), false)
    }

    func test_range_shouldEndWithTheLaterOneOfTodayAndTheOpenDay() {
        XCTAssertEqual(makeCalendar(chosenDay: testData.lesson).range.end, testData.today.date)
        XCTAssertEqual(makeCalendar(chosenDay: nil).range.end, testData.today.date)
        XCTAssertEqual(makeCalendar(chosenDay: testData.tomorrow).range.end, testData.tomorrow.date)
    }

    func test_didSelectDate_shouldGiveTheDay() {
        testee.dateSelection(selection, didSelectDate: testData.lesson.components)

        XCTAssertEqual(chosen, [testData.lesson])
    }

    func test_didSelectDate_whenTheTimeZoneHasChanged_shouldStillGiveTheDayOnThePage() {
        // One of them is always on another day than the phone at midnight.
        for zone in ["Pacific/Kiritimati", "Pacific/Pago_Pago"] {
            chosen = []
            var tapped = testData.lesson.components
            tapped.calendar?.timeZone = TimeZone(identifier: zone)!
            tapped.timeZone = TimeZone(identifier: zone)

            XCTAssertEqual(testee.dateSelection(selection, canSelectDate: tapped), true, zone)
            testee.dateSelection(selection, didSelectDate: tapped)
            XCTAssertEqual(chosen, [testData.lesson], zone)
        }
    }

    // MARK: - Weeks

    func test_calendar_inEachRegion_shouldBeginOnMondayAndGiveTheSameDay() {
        for region in ["en_US", "sv_SE", "ar_SA"] {
            let calendar = AttendanceCalendar.calendar(locale: Locale(identifier: region))
            XCTAssertEqual(calendar.firstWeekday, 2, region)
            XCTAssertEqual(calendar.identifier, .gregorian, region)

            // WHEN the calendar of the system says which day was tapped
            for day in [testData.lesson, AttendanceDay(year: 2026, month: 12, day: 31), AttendanceDay(year: 2027, month: 1, day: 1)] {
                chosen = []
                testee.dateSelection(selection, didSelectDate: calendar.dateComponents([.calendar, .era, .year, .month, .day], from: day.date))
                // THEN the server gets that day
                XCTAssertEqual(chosen, [day], region)
            }
        }
    }

    // MARK: - Private helpers

    private func makeCalendar(chosenDay: AttendanceDay?) -> AttendanceCalendar {
        AttendanceCalendar(
            chosenDay: chosenDay,
            today: testData.today,
            activeDays: .only(lessons: [testData.lesson], marked: [])
        ) { [weak self] in self?.chosen.append($0) }
    }
}
