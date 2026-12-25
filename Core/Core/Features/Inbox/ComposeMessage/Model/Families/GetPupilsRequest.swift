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

/// All pupils of a course, with what the school knows about their logins.
struct GetPupilsRequest: APIRequestable {
    typealias Response = [APIPupil]

    let course: Context

    var path: String { "\(course.pathComponent)/users" }
    var query: [APIQueryItem] {
        [
            .array("enrollment_type", ["student"]),
            .perPage(100)
        ]
    }
}

struct APIPupil: Codable, Equatable {
    /// The school's own mark for a small child who has no login.
    static let noLoginMark = "utan-inloggning-"

    let id: ID
    let name: String
    /// Nil if this teacher may not see it.
    let hasLogin: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, name, login_id, integration_id
    }

    init(id: ID, name: String, hasLogin: Bool?) {
        self.id = id
        self.name = name
        self.hasLogin = hasLogin
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(ID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        let mark = try container.decodeIfPresent(String.self, forKey: .integration_id)
        if mark?.hasPrefix(Self.noLoginMark) == true {
            hasLogin = false
        } else if container.contains(.login_id) {
            hasLogin = try container.decodeIfPresent(String.self, forKey: .login_id)?.nilIfEmpty != nil
        } else {
            hasLogin = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        if let hasLogin { try container.encode(hasLogin ? "login" : nil, forKey: .login_id) }
    }
}
