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
public enum AppRole: String, Equatable {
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

    /// Where only the teachers have a login, the app opens for nobody else. A person without a course counts as a student, so a teacher whose
    /// courses are not there yet has no view either, and does not see the one of a pupil.
    public var hasView: Bool { self == .teacher || SchoolLogin.servesPupils }

    /// Asks the server at each start, because a role can change. If it does not answer, the role of the last start counts, so that
    /// saved courses open without a network. Without a saved role this fails: a teacher must not get the view of a student. It also fails if
    /// the last role has no view, because the school can have added the teacher to a class since, and only the server knows it.
    public static func ofCurrentUser(env: AppEnvironment) -> AnyPublisher<AppRole, Error> {
        // The answer belongs to this person, also if another one logs in before it comes.
        var defaults = env.userDefaults
        let savedRole = defaults?.appRole

        return env.api.exhaust(GetOwnEnrollmentTypesRequest())
            .receive(on: DispatchQueue.main)
            .map { response, _ in AppRole(enrollmentTypes: response.map(\.type)) }
            .handleEvents(receiveOutput: { defaults?.appRole = $0 })
            .tryCatch { error -> Just<AppRole> in
                guard let savedRole, savedRole.hasView, !error.isRefusal else { throw error }
                return Just(savedRole)
            }
            .eraseToAnyPublisher()
    }
}

private extension Error {

    /// The server has answered, and it does not accept this login. A saved role must not hide that.
    var isRefusal: Bool {
        let error = self as NSError
        return self is APIError
            || (error.domain == NSError.Constants.domain && [HttpError.unauthorized, HttpError.forbidden].contains(error.code))
    }
}

extension SessionDefaults {

    var appRole: AppRole? {
        get { (self["appRole"] as? String).flatMap { AppRole(rawValue: $0) } }
        set { self["appRole"] = newValue?.rawValue }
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
