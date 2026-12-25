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

final class LoadFailureTests: XCTestCase {

    func test_init_whenNothingComesBack_shouldBeNoNetwork() {
        XCTAssertEqual(LoadFailure(URLError(.notConnectedToInternet)), .noNetwork)
        XCTAssertEqual(LoadFailure(URLError(.timedOut)), .noNetwork)
    }

    func test_init_whenServerAnswersWithFault_shouldBeServerFault() {
        XCTAssertEqual(LoadFailure(error(status: 500)), .serverFault)
        XCTAssertEqual(LoadFailure(error(status: 503)), .serverFault)
        XCTAssertEqual(LoadFailure(nil), .serverFault)
    }

    func test_init_whenLoginIsRefused_shouldBeServerFaultBecauseANewTryCanHelp() {
        XCTAssertEqual(LoadFailure(error(status: 401)), .serverFault)
        XCTAssertEqual(LoadFailure(APIError.unauthorized(localizedMessage: "some message")), .serverFault)
    }

    func test_init_whenPersonHasNoAccessOrPageIsGone_shouldBeNoAccess() {
        XCTAssertEqual(LoadFailure(error(status: 403)), .noAccess)
        XCTAssertEqual(LoadFailure(error(status: 404)), .noAccess)
    }

    // MARK: - Private helpers

    private func error(status: Int) -> Error {
        let response = HTTPURLResponse(url: .make(), statusCode: status, httpVersion: nil, headerFields: nil)
        return APIError.from(data: nil, response: response, error: NSError.instructureError("some error"))
    }
}
