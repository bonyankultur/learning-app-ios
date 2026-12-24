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

/// Which view one shared app opens after the login. The person's roles in their courses decide it.
public enum AppRole: Equatable {
    case student
    case teacher
    case parent

    /// A teacher who is also a parent gets the teacher's view, because it is the one with work to do.
    init(enrollmentTypes: [String]) {
        let staff = ["TeacherEnrollment", "TaEnrollment", "DesignerEnrollment"]
        if enrollmentTypes.contains(where: staff.contains) {
            self = .teacher
        } else if enrollmentTypes.contains("ObserverEnrollment"), !enrollmentTypes.contains("StudentEnrollment") {
            self = .parent
        } else {
            self = .student
        }
    }

    public static func ofCurrentUser(api: API) -> AnyPublisher<AppRole, Error> {
        api.makeRequest(GetOwnEnrollmentTypesRequest())
            .receive(on: DispatchQueue.main)
            .map { response, _ in AppRole(enrollmentTypes: response.map(\.type)) }
            .eraseToAnyPublisher()
    }
}

struct APIEnrollmentType: Codable, Equatable {
    let type: String
}

struct GetOwnEnrollmentTypesRequest: APIRequestable {
    typealias Response = [APIEnrollmentType]

    let path = "users/self/enrollments"
    let query: [APIQueryItem] = [
        .value("per_page", "100"),
        .array("state", ["active"])
    ]
}
