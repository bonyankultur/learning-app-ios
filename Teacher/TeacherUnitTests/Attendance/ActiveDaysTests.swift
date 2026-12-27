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
import XCTest

final class ActiveDaysTests: XCTestCase {

    private static let testData = (
        sunday17: AttendanceDay(year: 2027, month: 1, day: 17),
        sunday24: AttendanceDay(year: 2027, month: 1, day: 24),
        wednesday27: AttendanceDay(year: 2027, month: 1, day: 27),
        sunday31: AttendanceDay(year: 2027, month: 1, day: 31),
        sweden: TimeZone(identifier: "Europe/Stockholm") ?? .gmt
    )
    private lazy var testData = Self.testData

    private var testee: ActiveDays!

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    // MARK: - Which days are active

    func test_contains_shouldBeTheDaysWithALessonOrWithMarksUntilToday() {
        testee = .init(lessons: [testData.sunday17, testData.sunday31], marked: [testData.sunday24])

        XCTAssertEqual(contains(testData.sunday17), true)
        XCTAssertEqual(contains(testData.sunday24), true)
        XCTAssertEqual(contains(testData.wednesday27), false)
        // It has a lesson, but it has not come.
        XCTAssertEqual(contains(testData.sunday31), false)
        XCTAssertEqual(testee.contains(testData.sunday31, today: testData.sunday31), true)
    }

    func test_withMarks_shouldMakeTheDayActive() {
        testee = .init(lessons: [testData.sunday17], marked: [testData.sunday24])
        XCTAssertEqual(
            testee.withMarks(on: [testData.wednesday27]),
            .only(lessons: [testData.sunday17], marked: [testData.sunday24, testData.wednesday27])
        )
        XCTAssertEqual(ActiveDays.all.withMarks(on: [testData.wednesday27]), .all)
    }

    // MARK: - Nobody is locked out

    func test_init_whenAnAnswerIsMissingOrThereAreNoLessons_shouldBeAllDays() {
        XCTAssertEqual(ActiveDays(lessons: nil, marked: [testData.sunday17]), .all)
        XCTAssertEqual(ActiveDays(lessons: [testData.sunday17], marked: nil), .all)
        XCTAssertEqual(ActiveDays(lessons: [], marked: [testData.sunday17]), .all)
        XCTAssertNotEqual(ActiveDays(lessons: [testData.sunday17], marked: []), .all)
    }

    func test_all_shouldWorkAsWithoutTheRule() {
        testee = .all

        XCTAssertEqual(contains(testData.sunday17), true)
        XCTAssertEqual(contains(testData.wednesday27), true)
        XCTAssertEqual(contains(testData.sunday31), false)
        XCTAssertEqual(testee.opening(today: testData.wednesday27), .day(testData.wednesday27))
        XCTAssertEqual(testee.offersExtraLesson(today: testData.wednesday27), false)
    }

    // MARK: - Which day opens

    func test_opening_shouldBeTodayOrTheLatestLessonBefore() {
        testee = .init(lessons: [testData.sunday17, testData.sunday24, testData.sunday31], marked: [])
        XCTAssertEqual(testee.opening(today: testData.sunday24), .day(testData.sunday24))
        XCTAssertEqual(testee.opening(today: testData.wednesday27), .day(testData.sunday24))

        // WHEN there are marks on a day without a lesson
        testee = .init(lessons: [testData.sunday17, testData.sunday31], marked: [testData.sunday24])
        // THEN it opens by itself only while it is today
        XCTAssertEqual(testee.opening(today: testData.wednesday27), .day(testData.sunday17))
        XCTAssertEqual(testee.opening(today: testData.sunday24), .day(testData.sunday24))
    }

    func test_opening_beforeTheFirstLesson_shouldNameIt() {
        testee = .init(lessons: [testData.sunday31, testData.sunday24], marked: [])
        XCTAssertEqual(testee.opening(today: testData.sunday17), .waitsForFirstLesson(testData.sunday24))

        // WHEN there are marks already
        testee = .init(lessons: [testData.sunday31], marked: [testData.sunday17])
        // THEN
        XCTAssertEqual(testee.opening(today: testData.wednesday27), .waitsForFirstLesson(testData.sunday31))
        XCTAssertEqual(contains(testData.sunday17), true)
    }

    // MARK: - Extra lesson

    func test_offersExtraLesson_shouldBeOnlyOnADayThatIsNotActive() {
        testee = .init(lessons: [testData.sunday24], marked: [])

        XCTAssertEqual(testee.offersExtraLesson(today: testData.sunday24), false)
        XCTAssertEqual(testee.offersExtraLesson(today: testData.wednesday27), true)
        XCTAssertEqual(testee.offersExtraLesson(today: testData.sunday17), true)
    }

    // MARK: - Lessons in the calendar

    func test_lessons_shouldBeEventsWithATimeOfTheClassOrTheGroup() {
        let start = makeDate("2027-01-24T09:00:00Z")

        XCTAssertEqual(lessons(.make(start_at: start, context_code: "course_42")), [testData.sunday24])
        XCTAssertEqual(lessons(.make(start_at: start, context_code: "course_section_13")), [testData.sunday24])

        // WHEN it is of another group or class
        XCTAssertEqual(lessons(.make(start_at: start, context_code: "course_section_14")), [])
        XCTAssertEqual(lessons(.make(start_at: start, context_code: "course_4")), [])
        // WHEN it is no lesson
        XCTAssertEqual(lessons(.make(start_at: start, all_day: true, context_code: "course_42")), [])
        XCTAssertEqual(lessons(.make(start_at: nil, context_code: "course_42")), [])
        XCTAssertEqual(lessons(.make(start_at: start, context_code: "course_42", workflow_state: .deleted)), [])
        XCTAssertEqual(lessons(.make(start_at: start, context_code: "course_42", hidden: true)), [])
    }

    /// As a real server answers for the calendar of a class with the groups 13 and 14.
    func test_lessons_whenGroupsHaveTheirOwnTimes_shouldBeThoseOfTheOpenGroup() {
        let events: [APICalendarEvent] = [
            // A holiday.
            .make(start_at: makeDate("2026-11-07T00:00:00Z"), all_day: true, context_code: "course_42"),
            // A lesson of the whole class.
            .make(start_at: makeDate("2026-11-15T09:00:00Z"), context_code: "course_42"),
            // A lesson of group 14 only: the hidden event of the class, and the one of the group.
            .make(start_at: makeDate("2026-11-22T09:00:00Z"), context_code: "course_42", hidden: true),
            .make(start_at: makeDate("2026-11-22T09:00:00Z"), context_code: "course_section_14", effective_context_code: "course_42"),
            // A lesson on another day for each group.
            .make(start_at: makeDate("2026-11-28T09:00:00Z"), context_code: "course_42", hidden: true),
            .make(start_at: makeDate("2026-11-28T09:00:00Z"), context_code: "course_section_13", effective_context_code: "course_42"),
            .make(start_at: makeDate("2026-11-29T09:00:00Z"), context_code: "course_section_14", effective_context_code: "course_42")
        ]

        let group13 = ActiveDays.lessons(in: events, courseID: "42", groupID: "13", timeZone: testData.sweden)
        XCTAssertEqual(group13.map(\.text).sorted(), ["2026-11-15", "2026-11-28"])
        let group14 = ActiveDays.lessons(in: events, courseID: "42", groupID: "14", timeZone: testData.sweden)
        XCTAssertEqual(group14.map(\.text).sorted(), ["2026-11-15", "2026-11-22", "2026-11-29"])
    }

    func test_lessons_shouldBeOnTheDayAtThePlaceOfTheClass() {
        // It is Sunday the 24th in Sweden already.
        let event = APICalendarEvent.make(start_at: makeDate("2027-01-23T23:30:00Z"), context_code: "course_42")

        XCTAssertEqual(lessons(event), [testData.sunday24])
        XCTAssertEqual(lessons(event, timeZone: .gmt), [AttendanceDay(year: 2027, month: 1, day: 23)])
    }

    func test_lessons_whenTwoAreOnOneDay_shouldBeOneDay() {
        let events = ["2027-01-24T09:00:00Z", "2027-01-24T12:00:00Z"].map {
            APICalendarEvent.make(start_at: makeDate($0), context_code: "course_42")
        }

        XCTAssertEqual(ActiveDays.lessons(in: events, courseID: "42", groupID: "13", timeZone: testData.sweden), [testData.sunday24])
    }

    // MARK: - Day

    func test_day_shouldBeTheSameAsInTheMarks() {
        XCTAssertEqual(testData.sunday24.text, "2027-01-24")
        XCTAssertEqual(Status.dateFormatter.string(from: testData.sunday24.date), "2027-01-24")
        XCTAssertEqual(testData.sunday24.components.day, 24)
        XCTAssertEqual(AttendanceDay(year: 2026, month: 12, day: 31) < AttendanceDay(year: 2027, month: 1, day: 1), true)
    }

    func test_date_whenThePhoneComesToAnotherTimeZone_shouldStayOnTheDay() {
        let day = testData.sunday24
        let offset = TimeZone.current.secondsFromGMT(for: day.date)

        [-11, 11].forEach { hours in
            XCTAssertEqual(AttendanceDay(day.date, in: TimeZone(secondsFromGMT: offset + hours * 3600) ?? .gmt), day)
        }
    }

    func test_longText_shouldHaveACapitalLetterOnlyAtTheBeginningOfASentence() {
        let day = testData.sunday24

        XCTAssertEqual(day.longText, day.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        XCTAssertEqual(day.longTextAtTheBeginning.first?.isLowercase, false)
        XCTAssertEqual(day.longTextAtTheBeginning.dropFirst(), day.longText.dropFirst())
    }

    func test_day_shouldTakeOnlyTheTextOfTheServer() {
        XCTAssertEqual(AttendanceDay(text: "2027-01-24"), testData.sunday24)
        XCTAssertEqual(AttendanceDay(text: "2027-1-24"), nil)
        XCTAssertEqual(AttendanceDay(text: "2027-01-24T09:00:00Z"), nil)
        XCTAssertEqual(AttendanceDay(text: "some text"), nil)
    }

    // MARK: - Private helpers

    private func contains(_ day: AttendanceDay) -> Bool {
        testee.contains(day, today: testData.wednesday27)
    }

    private func lessons(_ event: APICalendarEvent, timeZone: TimeZone? = nil) -> Set<AttendanceDay> {
        ActiveDays.lessons(in: [event], courseID: "42", groupID: "13", timeZone: timeZone ?? testData.sweden)
    }

    private func makeDate(_ text: String) -> Date? {
        ISO8601DateFormatter().date(from: text)
    }
}
