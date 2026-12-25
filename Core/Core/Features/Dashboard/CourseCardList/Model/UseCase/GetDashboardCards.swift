//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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

/// A card for each current class and course.
///
/// Canvas has a list of cards of its own, but one course with a star takes all courses without a star out of it, and then the classes
/// are gone. So the cards come from the list of courses, which does not know stars.
public class GetDashboardCards: UseCase {
    public typealias Model = DashboardCard
    public typealias Response = [APIDashboardCard]

    public var cacheKey: String? { "get-dashboard-cards" }
    /// A teacher also sees the courses that are not published yet.
    static let coursesRequest = GetCurrentUserCoursesRequest(
        enrollmentState: .active,
        state: [.available, .unpublished],
        includes: [.courseImage, .term]
    )
    public var scope: Scope

    public init(showOnlyTeacherEnrollment: Bool = false) {
        if showOnlyTeacherEnrollment {
            let order = [NSSortDescriptor(key: #keyPath(DashboardCard.position), ascending: true)]
            let predicate = NSPredicate(format: "enrollmentType CONTAINS[cd] %@ OR enrollmentType CONTAINS[cd] %@", "teacher", "ta")
            scope = Scope(predicate: predicate, order: order)
        } else {
            scope = Scope.all(orderBy: #keyPath(DashboardCard.position))
        }
    }

    public func makeRequest(environment: AppEnvironment, completionHandler: @escaping RequestCallback) {
        let api = environment.api
        // Stars change nothing in the elementary mode, and only Canvas's own list says which courses are its subjects.
        guard !environment.k5.isK5Enabled else {
            api.makeRequest(GetDashboardCardsRequest(), callback: completionHandler)
            return
        }

        api.exhaust(Self.coursesRequest) { courses, response, error in
            guard let courses, error == nil else {
                completionHandler(nil, response, error ?? NSError.internalError())
                return
            }
            // Without the places there is still an order, so a failure here must not hide the classes.
            api.makeRequest(GetDashboardCardPositionsRequest()) { positions, _, _ in
                completionHandler(APIDashboardCard.cards(for: courses, positions: positions?.dashboard_positions ?? [:]), response, nil)
            }
        }
    }

    public func reset(context _: NSManagedObjectContext) {
        // We don't want the default implementation to delete everything, we'll delete what's no longer needed in the write method
    }

    public func write(response: [APIDashboardCard]?, urlResponse _: URLResponse?, to client: NSManagedObjectContext) {
        let idsToKeep = (response ?? []).map { $0.id.value }
        let objectsManagedByUseCase: [Model] = client.fetch(scope: scope)
        let objectsToDelete = objectsManagedByUseCase.filter { !idsToKeep.contains($0.id) }
        client.delete(objectsToDelete)

        response?.enumerated().forEach {
            Model.save($0.element, position: $0.offset, in: client)
        }
    }
}
