//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import Foundation

public struct APIDashboardCard: Codable, Equatable {
    let assetString: String
    let courseCode: String
    /** Teacher assigned hex color for K5 courses */
    let color: String?
    let enrollmentType: String
    let href: String
    let id: ID
    let image: String?
    let isHomeroom: Bool?
    let isK5Subject: Bool?
    let longName: String
    let originalName: String
    let position: Int?
    let shortName: String
    let subtitle: String
    let term: String?
}

extension APIDashboardCard {

    /// - parameter positions: The places of the courses in the order of the school, by context id, for example "course_1".
    static func cards(for courses: [APICourse], positions: [String: Int]) -> [APIDashboardCard] {
        var positionsByID: [String: Int] = [:]
        for (key, position) in positions {
            guard let context = Context(canvasContextID: key), context.contextType == .course else { continue }
            positionsByID[context.id] = position
        }
        return SchoolOrder(positions: positionsByID)
            .sort(courses.filter(\.isForDashboard)) { ($0.id.value, $0.course_code ?? "", $0.name ?? "") }
            .enumerated()
            .map { APIDashboardCard(course: $0.element, position: $0.offset) }
    }

    private init(course: APICourse, position: Int) {
        let name = course.name ?? course.course_code ?? ""
        assetString = course.context.canvasContextID
        courseCode = course.course_code ?? ""
        color = course.course_color
        enrollmentType = course.primaryEnrollmentType ?? ""
        href = "/" + course.context.pathComponent
        id = course.id
        image = course.image_download_url
        isHomeroom = course.homeroom_course
        isK5Subject = false
        longName = name
        originalName = course.original_name ?? name
        self.position = position
        shortName = name
        subtitle = ""
        // Canvas's standard term has no dates. Its name says nothing about the course.
        term = course.term?.start_at == nil && course.term?.end_at == nil ? nil : course.term?.name
    }
}

private extension APICourse {

    /// Students do not see a course before it is published.
    var isForDashboard: Bool {
        guard access_restricted_by_date != true, name != nil else { return false }
        guard workflow_state == .unpublished else { return true }
        return ["teacher", "ta", "designer"].contains { primaryEnrollmentType?.lowercased().hasPrefix($0) == true }
    }

    /// The list of courses has "teacher" where a card has "TeacherEnrollment". A person with more than one role is first a teacher.
    var primaryEnrollmentType: String? {
        let types = (enrollments ?? []).map(\.type)
        let first = ["teacher", "ta", "designer", "student", "observer"].lazy.compactMap { role in
            types.first { $0.lowercased().hasPrefix(role) }
        }.first ?? types.first
        return first.map { $0.hasSuffix("Enrollment") ? $0 : $0.capitalized + "Enrollment" }
    }
}

#if DEBUG
extension API {
    /// The cards come from two answers of the server. A test gives the cards, and this makes the answers.
    @discardableResult
    func mock(_: GetDashboardCards, value: [APIDashboardCard]) -> APIMock {
        let positions = value.enumerated().map { ("course_\($0.element.id.value)", $0.element.position ?? $0.offset) }
        mock(GetDashboardCardPositionsRequest(), value: .init(dashboard_positions: Dictionary(positions) { $1 }))
        return mock(GetDashboardCards.coursesRequest, value: value.map { card -> APICourse in
            .make(
                id: card.id,
                name: card.shortName,
                original_name: card.originalName,
                course_code: card.courseCode,
                course_color: card.color,
                workflow_state: .available,
                enrollments: [.make(enrollment_state: .active, type: card.enrollmentType)],
                homeroom_course: card.isHomeroom,
                image_download_url: card.image
            )
        })
    }
}

extension APIDashboardCard {
    static func make(
        assetString: String = "course_1",
        courseCode: String = "C1",
        color: String? = nil,
        enrollmentType: String = "StudentEnrollment",
        href: String = "/courses/1",
        id: ID = 1,
        image: String? = nil,
        isHomeroom: Bool? = false,
        isK5Subject: Bool? = false,
        longName: String = "Course 1",
        originalName: String = "Course 1",
        position: Int? = nil,
        shortName: String = "Course 1",
        subtitle: String = "enrolled as: Student",
        term: String? = nil
    ) -> APIDashboardCard {
        return APIDashboardCard(
            assetString: assetString,
            courseCode: courseCode,
            color: color,
            enrollmentType: enrollmentType,
            href: href,
            id: id,
            image: image,
            isHomeroom: isHomeroom,
            isK5Subject: isK5Subject,
            longName: longName,
            originalName: originalName,
            position: position,
            shortName: shortName,
            subtitle: subtitle,
            term: term
        )
    }
}
#endif

public struct GetDashboardCardsRequest: APIRequestable {
    public typealias Response = [APIDashboardCard]
    public var path: String { "dashboard/dashboard_cards" }
}
