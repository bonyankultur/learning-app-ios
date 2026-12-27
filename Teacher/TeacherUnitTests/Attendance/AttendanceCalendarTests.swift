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
        today: AttendanceDay(year: 2027, month: 1, day: 24)
    )
    private lazy var testData = Self.testData

    private var testee: AttendanceCalendar.Coordinator!
    private var selection: UICalendarSelectionSingleDate!
    private var chosen: [AttendanceDay] = []

    override func setUp() {
        super.setUp()
        chosen = []
        testee = .init(AttendanceCalendar(
            chosenDay: testData.today,
            today: testData.today,
            activeDays: .only(lessons: [testData.lesson], marked: [])
        ) { [weak self] in self?.chosen.append($0) })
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

    func test_didSelectDate_shouldGiveTheDay() {
        testee.dateSelection(selection, didSelectDate: testData.lesson.components)

        XCTAssertEqual(chosen, [testData.lesson])
    }
}
