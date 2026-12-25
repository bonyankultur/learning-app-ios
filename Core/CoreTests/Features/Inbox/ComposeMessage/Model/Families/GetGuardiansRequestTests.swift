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

final class GetGuardiansRequestTests: XCTestCase {

    private let testee = GetGuardiansRequest(userID: "7", course: .course("42"), pupilIDs: ["1", "2"])

    func test_variables() {
        XCTAssertEqual(testee.variables.userID, "7")
        XCTAssertEqual(testee.variables.course, "course_42")
        XCTAssertEqual(testee.variables.pupilIDs, ["1", "2"])
        XCTAssertEqual(testee.variables.pageSize, 100)
        XCTAssertNil(testee.variables.cursor)
    }

    func test_nextPageRequest() throws {
        // WHEN there is one more page
        var next = testee.nextPageRequest(from: try makeResponse(pageInfo: #"{ "endCursor": "some cursor", "hasNextPage": true }"#))
        // THEN
        XCTAssertEqual(next?.variables.cursor, "some cursor")
        XCTAssertEqual(next?.variables.pupilIDs, ["1", "2"])

        // WHEN there is none
        next = testee.nextPageRequest(from: try makeResponse(pageInfo: #"{ "endCursor": "some cursor", "hasNextPage": false }"#))
        // THEN
        XCTAssertNil(next)
    }

    func test_response_shouldSayWhoseGuardianEachOneIs() throws {
        let guardians = try makeResponse().page

        XCTAssertEqual(guardians.map(\.id.value), ["4"])
        XCTAssertEqual(guardians.first?.name, "name 4")
        // One place in the course has no pupil yet
        XCTAssertEqual(guardians.first?.pupilIDs, ["1", "2"])
    }

    func test_response_whenTheListIsMissing_shouldBeAnError() {
        for json in [
            #"{ "data": { "user": null } }"#,
            #"{ "data": { "user": { "recipientsObservers": null } } }"#,
            #"{ "errors": [{ "message": "some error" }] }"#,
            // More pages, but no way to them
            #"{ "data": { "user": { "recipientsObservers": { "nodes": [], "pageInfo": { "endCursor": null, "hasNextPage": true } } } } }"#
        ] {
            XCTAssertThrowsError(try JSONDecoder().decode(APIGuardiansResponse.self, from: Data(json.utf8)), json)
        }
    }

    // MARK: - Private helpers

    private func makeResponse(pageInfo: String = #"{ "endCursor": null, "hasNextPage": false }"#) throws -> APIGuardiansResponse {
        let json = """
            { "data": { "user": { "recipientsObservers": {
                "nodes": [{
                    "id": "4", "name": "name 4",
                    "observerEnrollmentsConnection": { "nodes": [
                        { "associatedUser": { "id": "1" } }, { "associatedUser": { "id": "2" } }, { "associatedUser": null }
                    ] }
                }],
                "pageInfo": \(pageInfo)
            } } } }
            """
        return try JSONDecoder().decode(APIGuardiansResponse.self, from: Data(json.utf8))
    }
}
