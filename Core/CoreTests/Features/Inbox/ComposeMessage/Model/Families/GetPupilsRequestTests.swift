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

final class GetPupilsRequestTests: XCTestCase {

    func test_request() {
        let testee = GetPupilsRequest(course: .course("42"))

        XCTAssertEqual(testee.path, "courses/42/users")
        XCTAssertEqual(testee.query, [.array("enrollment_type", ["student"]), .perPage(100)])
    }

    func test_hasLogin() throws {
        // WHEN the server gives a login
        XCTAssertEqual(try decode(#"{ "id": "1", "name": "name 1", "login_id": "some login" }"#).hasLogin, true)
        // WHEN it says that there is none
        XCTAssertEqual(try decode(#"{ "id": "1", "name": "name 1", "login_id": null }"#).hasLogin, false)
        // WHEN the school has marked the child
        XCTAssertEqual(
            try decode(#"{ "id": "1", "name": "name 1", "login_id": "some login", "integration_id": "utan-inloggning-1" }"#).hasLogin,
            false
        )
        XCTAssertEqual(try decode(#"{ "id": "1", "name": "name 1", "login_id": "some login", "integration_id": "other" }"#).hasLogin, true)
        // WHEN this teacher may not see it
        XCTAssertEqual(try decode(#"{ "id": "1", "name": "name 1" }"#).hasLogin, nil)
    }

    private func decode(_ json: String) throws -> APIPupil {
        try JSONDecoder().decode(APIPupil.self, from: Data(json.utf8))
    }
}
