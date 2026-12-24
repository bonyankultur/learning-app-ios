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
import Foundation

/// What a parent needs to know about one course of a small child: what is missing, or else what is next.
public struct CourseHomework: Equatable {
    let missingCount: Int
    let nextDueDate: Date?

    public var text: String {
        if missingCount > 0 {
            return String.localizedStringWithFormat(String(localized: "%d assignments missing", bundle: .core), missingCount)
        }
        if let nextDueDate {
            return String.localizedStringWithFormat(String(localized: "Homework due %@", bundle: .core), nextDueDate.homeworkDateString)
        }
        return String(localized: "No homework right now", bundle: .core)
    }
}

/// Asks once for all courses of a child, and gives an answer for each of them.
public struct CourseHomeworkInteractor {
    private let env: AppEnvironment

    public init(env: AppEnvironment) {
        self.env = env
    }

    public func homework(ofStudent studentID: String, inCourses courseIDs: [String]) -> AnyPublisher<[String: CourseHomework], Error> {
        let now = Clock.now
        let request = GetPlannablesRequest(
            userID: studentID,
            // A term back for what is missing. Homework after four weeks is not of today.
            startDate: now.addDays(-180),
            endDate: now.addDays(28),
            contextCodes: courseIDs.map { Context(.course, id: $0).canvasContextID },
            filter: "incomplete_items"
        )
        return env.api
            .makeRequest(request)
            .map { response in
                let itemsByCourseID = Dictionary(grouping: response.body) { $0.course_id?.value ?? "" }
                return Dictionary(uniqueKeysWithValues: courseIDs.map { id in
                    (id, CourseHomework(items: itemsByCourseID[id] ?? [], now: now))
                })
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }
}

private extension CourseHomework {

    init(items: [APIPlannable], now: Date) {
        // Only homework has a submission. Pages, events and notes have none.
        let homework = items.compactMap { item in
            item.submissions?.value1.map { (dueDate: item.plannable_date, submission: $0) }
        }
        .filter { $0.submission.submitted != true && $0.submission.graded != true && $0.submission.excused != true }

        missingCount = homework.filter { $0.submission.missing == true }.count
        nextDueDate = homework.map(\.dueDate).filter { $0 >= now }.min()
    }
}

private extension Date {

    /// The day of the week is enough for the next days: "Sat 10:00 AM".
    var homeworkDateString: String {
        let calendar = Cal.currentCalendar
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: Clock.now), to: calendar.startOfDay(for: self)).day ?? 0
        return days < 7 ? formatted(.dateTime.weekday(.abbreviated).hour().minute()) : shortDateTimeString
    }
}
