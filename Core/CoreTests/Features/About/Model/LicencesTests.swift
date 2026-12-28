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
import TestsFoundation
import XCTest

final class LicencesTests: CoreTestCase {

    func test_list_shouldBeInTheAppWithATextForEachPart() throws {
        let testee = try XCTUnwrap(Licences.load())

        XCTAssertEqual(testee.app.name, "Canvas")
        XCTAssertEqual(testee.app.paragraphs.first?.hasPrefix("GNU AFFERO GENERAL PUBLIC LICENSE"), true)
        XCTAssertEqual(testee.parts.contains { $0.name == "Scheherazade New" }, true)
        for part in testee.parts {
            XCTAssertEqual(part.paragraphs.count > 2, true, part.name)
        }
    }

    func test_paragraphs_shouldJoinTheLinesAndKeepEachWord() {
        let testee = makePart(text: "some title\n\nfirst line\n  second line\n\n\nlast")

        XCTAssertEqual(testee.paragraphs, ["some title", "first line second line", "last"])
    }

    func test_paragraphs_whenTheLinesHaveTheEndsOfWindows() {
        XCTAssertEqual(makePart(text: "one\r\ntwo\r\n\r\nthree").paragraphs, ["one two", "three"])
    }

    func test_paragraphs_whenAnEmptyLineHoldsSpaces_shouldStillCountAsEmpty() {
        XCTAssertEqual(makePart(text: "one\n \ntwo\n \t\n  \nthree\n  four").paragraphs, ["one", "two", "three four"])
    }

    func test_subtitle() {
        XCTAssertEqual(makePart(version: "4.2").subtitle, "4.2 · some licence")
        XCTAssertEqual(makePart(version: nil).subtitle, "some licence")
    }

    // MARK: - Private helpers

    private func makePart(version: String? = nil, text: String = "some text") -> Licences.Part {
        .init(name: "some name", version: version, licence: "some licence", text: text)
    }
}
