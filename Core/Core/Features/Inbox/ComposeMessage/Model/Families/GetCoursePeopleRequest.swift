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

/// All people of a course with one role, and what the school knows about their logins.
struct GetCoursePeopleRequest: APIRequestable {
    typealias Response = [APICoursePerson]

    enum Role {
        case pupils, teachers

        var types: [String] {
            switch self {
            case .pupils: ["student"]
            case .teachers: ["teacher", "ta"]
            }
        }
    }

    let course: Context
    let role: Role

    var path: String { "\(course.pathComponent)/users" }
    var query: [APIQueryItem] {
        [
            .array("enrollment_type", role.types),
            // A pupil who is left out here would get the message without the guardians.
            .array("enrollment_state", ["active", "invited", "inactive", "completed"]),
            .perPage(100)
        ]
    }
}

struct APICoursePerson: Codable, Equatable {
    /// The school's own mark for a small child who has no login.
    private static let noLoginMark = "utan-inloggning-"

    let id: ID
    let name: String
    /// Canvas leaves it out for a person without a login, and also if this teacher may not see it. See `GetLoginRightsRequest`.
    let login_id: String?
    let integration_id: String?

    private var isMarkedWithoutLogin: Bool { integration_id?.hasPrefix(Self.noLoginMark) == true }

    /// - returns: Nil if this teacher may not see it.
    func hasLogin(rights: APILoginRights) -> Bool? {
        isMarkedWithoutLogin ? false : rights.areComplete ? login_id != nil : nil
    }
}

/// Without both rights, this teacher does not see who has no login. An assistant can have only the first one, and then the school's mark is
/// missing without a word.
struct GetLoginRightsRequest: APIRequestable {
    typealias Response = APILoginRights

    let course: Context

    var path: String { "\(course.pathComponent)/permissions" }
    var query: [APIQueryItem] { [.array("permissions", ["view_user_logins", "read_sis"])] }
}

struct APILoginRights: Codable, Equatable {
    let view_user_logins: Bool?
    let read_sis: Bool?

    var areComplete: Bool { view_user_logins == true && read_sis == true }
}
