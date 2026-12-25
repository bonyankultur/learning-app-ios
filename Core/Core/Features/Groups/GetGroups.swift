//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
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
import CoreData

class GetGroups: CollectionUseCase {
    typealias Model = Group
    let context: Context
    let cacheKey: String?
    let request: GetGroupsRequest
    let scope: Scope

    init(context: Context = Context.currentUser) {
        self.context = context
        cacheKey = "\(context.pathComponent)/groups"
        request = GetGroupsRequest(context: context)
        scope = .where(#keyPath(Group.contextRaw), equals: context.canvasContextID)
    }

    func reset(context client: NSManagedObjectContext) {
        Group.delete(in: scope, client: client)
    }

    func write(response: [APIGroup]?, urlResponse: URLResponse?, to client: NSManagedObjectContext) {
        response?.forEach { item in
            let group = Group.save(item, in: client)
            group.context = context
        }
    }
}

public class GetGroup: APIUseCase {
    public let groupID: String
    public typealias Model = Group

    public var request: GetGroupRequest {
        return GetGroupRequest(id: groupID)
    }

    public var scope: Scope {
        return Scope(predicate: NSPredicate(format: "%K == %@", #keyPath(Group.id), groupID), order: [])
    }

    public var cacheKey: String? {
        return "get-group-\(groupID)"
    }

    public init(groupID: String) {
        self.groupID = groupID
    }
}

/// All current groups of the person. Canvas's list of favorite groups would leave out the others after the first star.
public class GetDashboardGroups: APIUseCase {
    public typealias Model = Group
    public typealias Response = Request.Response

    public var cacheKey: String? { "users/self/groups/dashboard" }
    public var request: GetGroupsRequest { GetGroupsRequest(context: .currentUser) }
    public var scope: Scope {
        let showOnDashboard = NSPredicate(key: #keyPath(Group.showOnDashboard), equals: true)
        let accessRestrictedByDate = NSCompoundPredicate(orPredicateWithSubpredicates: [
            NSPredicate(key: #keyPath(Group.course.accessRestrictedByDate), equals: false),
            NSPredicate(format: "%K == nil", #keyPath(Group.course))
        ])
        let predicate = NSCompoundPredicate(
            andPredicateWithSubpredicates: [
                showOnDashboard,
                accessRestrictedByDate
            ]
        )

        return Scope(
            predicate: predicate,
            order: [
                NSSortDescriptor(key: #keyPath(Group.name), ascending: true, naturally: true),
                NSSortDescriptor(key: #keyPath(Group.id), ascending: true, naturally: true)
            ]
        )
    }

    public init() {}

    public func reset(context: NSManagedObjectContext) {
        // Other pages save these groups too, so they only leave the dashboard.
        let groups: [Group] = context.fetch(NSPredicate(key: #keyPath(Group.showOnDashboard), equals: true))
        groups.forEach { $0.showOnDashboard = false }
    }

    public func write(response: [APIGroup]?, urlResponse: URLResponse?, to client: NSManagedObjectContext) {
        response?.forEach { item in
            Group.save(item, in: client).showOnDashboard = !item.concluded && item.can_access != false
        }
    }
}

private extension Group {

    /// The list of a course has the groups of the person and those of others. A new load of it must not take the person's own off the dashboard.
    static func delete(in scope: Scope, client: NSManagedObjectContext) {
        let groups: [Group] = client.fetch(scope: scope)
        client.delete(groups.filter { !$0.showOnDashboard })
    }
}

public class GetGroupsInCategory: CollectionUseCase {
    public typealias Model = Group
    public let cacheKey: String?
    public let request: GetGroupsInCategoryRequest
    public let scope: Scope

    public init(_ groupCategoryID: String?) {
        let groupCategoryID = groupCategoryID ?? ""
        cacheKey = "group_categories/\(groupCategoryID)/groups"
        request = GetGroupsInCategoryRequest(groupCategoryID: groupCategoryID)
        scope = .where(
            #keyPath(Group.groupCategoryID), equals: groupCategoryID,
            orderBy: #keyPath(Group.name), naturally: true
        )
    }

    public func makeRequest(environment: AppEnvironment, completionHandler: @escaping ([APIGroup]?, URLResponse?, Error?) -> Void) {
        // Skip making a request for empty groupCategoryID so this can be an empty list
        guard !request.groupCategoryID.isEmpty else { return completionHandler(nil, nil, nil) }
        environment.api.makeRequest(request, callback: completionHandler)
    }

    public func reset(context client: NSManagedObjectContext) {
        Group.delete(in: scope, client: client)
    }

    public func write(response: [APIGroup]?, urlResponse: URLResponse?, to client: NSManagedObjectContext) {
        response?.forEach { item in
            Group.save(item, in: client)
        }
    }
}
