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

@testable import Teacher
import XCTest

final class LaunchPageTests: XCTestCase {

    private static let testData = (
        host: "some.domain.com",
        fields: """
            <input type="hidden" name="name_1" id="id_1" value="å +&amp;lt;&#39;&quot;" autocomplete="off" />
            <input value="value=2" type="hidden" name="name[2]">
            <input type="hidden" name="name_3" />
            """
    )
    private lazy var testData = Self.testData

    // MARK: - Launch form

    func test_launchForm_shouldHaveEachFieldUnchanged() {
        let page = makePage("""
            <form action="https://another.domain.com/search"><input name="some name" value="some value"></form>
            <form id="some_id" method="POST"
                  action="https://some.domain.com/launch?a=2&amp;b=3">\(testData.fields)</form>
            """)

        let request = page.launchForm(toHost: testData.host)

        XCTAssertEqual(request?.url?.absoluteString, "https://some.domain.com/launch?a=2&b=3")
        XCTAssertEqual(request?.httpMethod, "POST")
        XCTAssertEqual(request?.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
        XCTAssertEqual(
            request?.httpBody.map { String(decoding: $0, as: UTF8.self) },
            "name_1=%C3%A5%20%2B%26lt%3B%27%22&name%5B2%5D=value%3D2&name_3="
        )
    }

    func test_launchForm_whenThereIsNoFormForTheHost_shouldBeNil() {
        XCTAssertNil(makePage("<form action=\"https://another.domain.com\"></form>").launchForm(toHost: testData.host))
        XCTAssertNil(makePage("some text").launchForm(toHost: testData.host))
    }

    // MARK: - Security code

    func test_securityCode() {
        XCTAssertEqual(
            makePage("<meta name=\"some name\" content=\"7\"><meta name=\"csrf-token\" content=\"a+b/c==\" />").securityCode,
            "a+b/c=="
        )
        XCTAssertEqual(makePage("<meta name=\"csrf-token\" content=\"\">").securityCode, nil)
        XCTAssertEqual(makePage("some text").securityCode, nil)
    }

    // MARK: - Private helpers

    private func makePage(_ html: String) -> LaunchPage {
        LaunchPage(data: Data(html.utf8))
    }
}
