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

import Core
import Foundation

/// One day of the attendance, without a time. The server of the attendance writes it like this too: "2027-01-24".
struct AttendanceDay: Hashable, Comparable {
    let text: String

    /// The day on which something happens at the place of the class. A lesson at 10 in Sweden stays on its day, also on a phone far away.
    init(_ moment: Date, in timeZone: TimeZone) {
        let parts = Self.calendar(in: timeZone).dateComponents([.year, .month, .day], from: moment)
        self.init(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0)
    }

    init(year: Int, month: Int, day: Int) {
        text = String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Nil if it is not a day as the server writes it.
    init?(text: String) {
        guard text.wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil else { return nil }
        self.text = text
    }

    static func < (one: Self, other: Self) -> Bool { one.text < other.text }

    var components: DateComponents {
        let numbers = text.split(separator: "-").compactMap { Int($0) }
        return DateComponents(calendar: Self.calendar(in: .current), year: numbers[0], month: numbers[1], day: numbers[2])
    }

    /// The same day in the calendar of the phone, for a text on the screen and for a mark. It is noon, because midnight would be on the day
    /// before as soon as the phone comes to another time zone.
    var date: Date {
        var noon = components
        noon.hour = 12
        return noon.date ?? Clock.now
    }

    /// "söndag 10 januari", for the middle of a sentence.
    var longText: String { date.formatted(.dateTime.weekday(.wide).day().month(.wide)) }

    /// "Söndag 10 januari", for the beginning of a sentence.
    var longTextAtTheBeginning: String { longText.prefix(1).localizedUppercase + longText.dropFirst() }

    /// Not the calendar of the phone: that can be one with other years.
    private static func calendar(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// The days on which a teacher can mark one group: those with a lesson, and those that have marks already.
///
/// Whatever is missing, no teacher may be locked out. So all days count if there is no answer, or if the group has no lessons in its calendar.
enum ActiveDays: Equatable {
    case all
    case only(lessons: Set<AttendanceDay>, marked: Set<AttendanceDay>)

    enum Opening: Equatable {
        case day(AttendanceDay)
        /// There is no day to mark yet.
        case waitsForFirstLesson(AttendanceDay)
    }

    /// - parameters:
    ///   - lessons: Also those that are still to come. Nil if there was no answer.
    ///   - marked: Nil if there was no answer.
    init(lessons: Set<AttendanceDay>?, marked: Set<AttendanceDay>?) {
        if let lessons, let marked, !lessons.isEmpty {
            self = .only(lessons: lessons, marked: marked)
        } else {
            self = .all
        }
    }

    /// Nobody can be present on a day that has not come.
    func contains(_ day: AttendanceDay, today: AttendanceDay) -> Bool {
        guard day <= today else { return false }
        return switch self {
        case .all: true
        case .only(let lessons, let marked): lessons.contains(day) || marked.contains(day)
        }
    }

    func withMarks(on days: Set<AttendanceDay>) -> ActiveDays {
        guard case .only(let lessons, let marked) = self else { return self }
        return .only(lessons: lessons, marked: marked.union(days))
    }

    func opening(today: AttendanceDay) -> Opening {
        guard case .only(let lessons, _) = self, !contains(today, today: today) else { return .day(today) }
        // An earlier day with marks can be chosen, but it does not open by itself: a student who came from another group brings the marks of
        // that group along. The teacher would mark the whole group on a day on which it had no lesson.
        if let latest = lessons.filter({ $0 < today }).max() { return .day(latest) }
        // Without a lesson until today, all of them are still to come.
        return lessons.min().map { .waitsForFirstLesson($0) } ?? .day(today)
    }

    /// For a lesson that is not in the calendar.
    func offersExtraLesson(today: AttendanceDay) -> Bool { !contains(today, today: today) }

    // MARK: - Lessons in the calendar of Canvas

    /// - parameters:
    ///   - events: Of the class and of all groups that the teacher may see.
    static func lessons(
        in events: [APICalendarEvent],
        courseID: String,
        groupID: String,
        timeZone: TimeZone
    ) -> Set<AttendanceDay> {
        let calendars = ["course_\(courseID)", "course_section_\(groupID)"]
        let days = events.compactMap { event -> AttendanceDay? in
            // An event of a whole day is a holiday or a note. A hidden one only holds together the events of single groups, and
            // starts with the earliest of them.
            guard calendars.contains(event.context_code), !event.all_day, event.hidden != true, event.workflow_state != .deleted,
                  let start = event.start_at
            else { return nil }
            return AttendanceDay(start, in: timeZone)
        }
        return Set(days)
    }
}
