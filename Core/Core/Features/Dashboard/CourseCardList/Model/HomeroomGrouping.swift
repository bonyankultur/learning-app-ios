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

import CoreData
import Foundation

/// Groups the courses of a class under the class itself, outside the elementary (K5) mode.
///
/// Canvas marks a class as a homeroom, but its API does not say which courses belong to it. The course codes
/// say it instead: a class with the code "S6" has the courses "S6/Reading" and "S6/Writing".
extension Array where Element == DashboardCard {

    var homerooms: [DashboardCard] { filter(\.isHomeroom) }

    func courses(inHomeroom homeroom: DashboardCard) -> [DashboardCard] {
        filter { !$0.isHomeroom && $0.belongs(to: homeroom) }
    }

    /// The cards for the dashboard: each class, and the courses that are not in any class.
    var withoutHomeroomCourses: [DashboardCard] {
        let homerooms = homerooms
        return filter { card in
            card.isHomeroom || !homerooms.contains { card.belongs(to: $0) }
        }
    }
}

extension DashboardCard {

    /// Only the card of a course says whether it is a class, so pages that know just the course ask here.
    static func isHomeroom(courseID: String, in context: NSManagedObjectContext) -> Bool {
        let card: DashboardCard? = context.first(where: #keyPath(DashboardCard.id), equals: courseID)
        return card?.isHomeroom == true
    }
}

extension Course {

    /// Canvas has no field for the ages of a class. The school ends the description with them: "4–7 år".
    /// A description without ages, or with other words, gives false.
    public var isForSmallChildren: Bool {
        guard
            let ages = publicDescription?.firstMatch(of: #/(\d+)\s*[-–]\s*(\d+)\s*år\s*$/#),
            let oldest = Int(ages.2)
        else { return false }
        return oldest <= 9
    }

    /// The class that this course belongs to. A parent has no dashboard cards of a child, only the courses.
    public func homeroom(in courses: [Course]) -> Course? {
        courses.first { courseCode?.isCourseCode(inHomeroom: $0.courseCode ?? "") == true }
    }

    /// "Quran · Senior 6". A teacher can have two courses with the same name, and only the class tells them apart.
    /// A class, and a course without a class, has only its name.
    public var nameWithClass: String? {
        name.map { Self.nameWithClass($0, courseCode: courseCode, in: managedObjectContext) }
    }

    /// For a row that is not a `Course` itself. The class comes from what the app has saved, so a list can ask for each row.
    static func nameWithClass(_ name: String, courseCode: String?, in database: NSManagedObjectContext?) -> String {
        guard let courseCode, courseCode.contains("/"), let database else { return name }
        let cards: [DashboardCard] = database.fetch(NSPredicate(format: "%K == YES", #keyPath(DashboardCard.isHomeroom)))
        var homeroomName = cards.first { courseCode.isCourseCode(inHomeroom: $0.courseCode) }?.shortName
        if homeroomName == nil {
            // A parent has no cards.
            let courses: [Course] = database.fetch(NSPredicate(format: "%K != nil", #keyPath(Course.courseCode)))
            homeroomName = courses.first { courseCode.isCourseCode(inHomeroom: $0.courseCode ?? "") }?.name
        }
        return homeroomName.map { "\(name) · \($0)" } ?? name
    }

    /// For a row that knows only the number of its course. A row of a group or a person keeps its name.
    static func nameWithClass(_ name: String, of context: Context?, in database: NSManagedObjectContext?) -> String {
        guard let context, context.contextType == .course else { return name }
        let course: Course? = database?.first(where: #keyPath(Course.id), equals: context.id)
        return nameWithClass(name, courseCode: course?.courseCode, in: database)
    }
}

private extension DashboardCard {

    func belongs(to homeroom: DashboardCard) -> Bool {
        courseCode.isCourseCode(inHomeroom: homeroom.courseCode)
    }
}

private extension String {

    func isCourseCode(inHomeroom homeroomCode: String) -> Bool {
        !homeroomCode.isEmpty && hasPrefix(homeroomCode + "/")
    }
}
