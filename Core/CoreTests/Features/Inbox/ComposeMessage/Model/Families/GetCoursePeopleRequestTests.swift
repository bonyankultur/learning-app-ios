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

@testable import Core
import XCTest

final class GetCoursePeopleRequestTests: XCTestCase {

    func test_request() {
        let states = APIQueryItem.array("enrollment_state", ["active", "invited", "inactive", "completed"])
        var testee = GetCoursePeopleRequest(course: .course("42"), role: .pupils)
        XCTAssertEqual(testee.path, "courses/42/users")
        XCTAssertEqual(testee.query, [.array("enrollment_type", ["student"]), states, .perPage(100)])

        testee = GetCoursePeopleRequest(course: .course("42"), role: .teachers)
        XCTAssertEqual(testee.query, [.array("enrollment_type", ["teacher", "ta"]), states, .perPage(100)])
    }

    func test_login() throws {
        let pupils = try JSONDecoder().decode([APICoursePerson].self, from: Data("""
            [
                { "id": "1", "name": "name 1", "integration_id": null, "login_id": "some login" },
                { "id": "2", "name": "name 2", "integration_id": null },
                { "id": "3", "name": "name 3", "integration_id": "utan-inloggning-3", "login_id": "some login" },
                { "id": "4", "name": "name 4", "integration_id": "other" }
            ]
            """.utf8))

        XCTAssertEqual(pupils.map(\.login_id), ["some login", nil, "some login", nil])
        XCTAssertEqual(pupils.map { $0.hasLogin(rights: .init(view_user_logins: true, read_sis: true)) }, [true, false, false, false])
        // Without both rights only the mark of the school counts
        XCTAssertEqual(pupils.map { $0.hasLogin(rights: .init(view_user_logins: true, read_sis: false)) }, [nil, nil, false, nil])
    }

    func test_loginRights_shouldNeedBoth() throws {
        let testee = GetLoginRightsRequest(course: .course("42"))
        XCTAssertEqual(testee.path, "courses/42/permissions")
        XCTAssertEqual(testee.query, [.array("permissions", ["view_user_logins", "read_sis"])])

        XCTAssertEqual(APILoginRights(view_user_logins: true, read_sis: true).areComplete, true)
        // An assistant sees a login, but not the mark of the school
        XCTAssertEqual(APILoginRights(view_user_logins: true, read_sis: false).areComplete, false)
        XCTAssertEqual(APILoginRights(view_user_logins: nil, read_sis: true).areComplete, false)
    }
}
