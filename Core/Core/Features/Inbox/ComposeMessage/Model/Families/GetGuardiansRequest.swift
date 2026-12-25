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

import Foundation

/// The guardians to whom this teacher may write, for some pupils of a course. Each one says whose guardian it is, also for the brothers
/// and sisters in the course who are not chosen.
struct GetGuardiansRequest: APIGraphQLPagedRequestable {
    typealias Response = APIGuardiansResponse

    static let operationName = "GuardiansOfPupilsQuery"
    static let query = """
        query \(operationName)($userID: ID!, $course: String!, $pupilIDs: [String!]!, $pageSize: Int!, $cursor: String) {
            user: legacyNode(_id: $userID, type: User) {
                ... on User {
                    recipientsObservers(contextCode: $course, recipientIds: $pupilIDs, first: $pageSize, after: $cursor) {
                        nodes {
                            id: _id
                            name
                            observerEnrollmentsConnection(contextCode: $course) {
                                nodes {
                                    associatedUser {
                                        id: _id
                                    }
                                }
                            }
                        }
                        pageInfo {
                            endCursor
                            hasNextPage
                        }
                    }
                }
            }
        }
        """

    struct Variables: Codable, Equatable {
        let userID: String
        let course: String
        let pupilIDs: [String]
        let pageSize: Int
        let cursor: String?
    }

    let variables: Variables

    /// - parameters:
    ///   - pageSize: Canvas gives 100 at most, and 20 if nobody says a number.
    init(userID: String, course: Context, pupilIDs: [String], pageSize: Int = 100, cursor: String? = nil) {
        variables = Variables(userID: userID, course: course.canvasContextID, pupilIDs: pupilIDs, pageSize: pageSize, cursor: cursor)
    }

    private init(variables: Variables) {
        self.variables = variables
    }

    func nextPageRequest(from response: APIGuardiansResponse) -> GetGuardiansRequest? {
        guard let cursor = response.data.user.recipientsObservers.pageInfo.nextCursor else { return nil }
        return GetGuardiansRequest(variables: Variables(
            userID: variables.userID,
            course: variables.course,
            pupilIDs: variables.pupilIDs,
            pageSize: variables.pageSize,
            cursor: cursor
        ))
    }
}

/// Nothing here is optional without a reason: an answer without the list must be an error, and never "no guardians".
struct APIGuardiansResponse: PagedResponse, Equatable {

    struct Data: Codable, Equatable {
        let user: User
    }

    struct User: Codable, Equatable {
        let recipientsObservers: Guardians
    }

    struct Guardians: Codable, Equatable {
        let nodes: [Guardian]
        let pageInfo: APIPageInfo

        init(nodes: [Guardian], pageInfo: APIPageInfo) {
            self.nodes = nodes
            self.pageInfo = pageInfo
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            nodes = try container.decode([Guardian].self, forKey: .nodes)
            pageInfo = try container.decode(APIPageInfo.self, forKey: .pageInfo)
            if pageInfo.hasNextPage, pageInfo.endCursor == nil {
                throw DecodingError.dataCorruptedError(forKey: .pageInfo, in: container, debugDescription: "There are more guardians, but no way to them")
            }
        }
    }

    struct Guardian: Codable, Equatable {
        let id: ID
        let name: String
        let observerEnrollmentsConnection: Enrollments

        var pupilIDs: [String] { observerEnrollmentsConnection.nodes.compactMap { $0.associatedUser?.id.value } }
    }

    struct Enrollments: Codable, Equatable {
        let nodes: [Enrollment]
    }

    struct Enrollment: Codable, Equatable {
        /// Nil for a guardian who is in the course, but not for a pupil yet.
        let associatedUser: Pupil?
    }

    struct Pupil: Codable, Equatable {
        let id: ID
    }

    let data: Self.Data

    var page: [Guardian] { data.user.recipientsObservers.nodes }
}
