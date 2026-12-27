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

import XCTest
@testable import Core

final class SchoolTermsTests: XCTestCase {

    func test_updated_shouldTellMissingTermsFromAnError() {
        let terms = SchoolTerms.unknown

        XCTAssertEqual(terms.updated(with: .make(content: "some terms"), error: nil), .present)
        XCTAssertEqual(terms.updated(with: .make(content: nil), error: nil), .missing)
        XCTAssertEqual(terms.updated(with: .make(content: " \n"), error: nil), .missing)
        XCTAssertEqual(terms.updated(with: nil, error: NSError.internalError()), .present)
    }

    func test_updated_whenTermsWereMissing_shouldNotBringThemBackWithAnError() {
        XCTAssertEqual(SchoolTerms.missing.updated(with: nil, error: NSError.internalError()), .missing)
        XCTAssertEqual(SchoolTerms.missing.updated(with: .make(content: "some terms"), error: nil), .present)
    }
}
