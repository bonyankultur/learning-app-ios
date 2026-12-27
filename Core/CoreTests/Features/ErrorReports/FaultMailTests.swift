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

final class FaultMailTests: CoreTestCase {

    private static let testData = (
        address: "support@example.com",
        appName: "Some School",
        body: """
        What did you do?

        What happened?

        Write no names of pupils. Send no pictures that show names.

        App: 1.2 (42) · iOS: 27.2 · iPhone17,1
        """
    )
    private lazy var testData = Self.testData

    func test_init_whenTheSchoolHasNoAddress_shouldBeNil() {
        // WHEN
        useSchool()
        // THEN
        XCTAssertNil(FaultMail())

        // WHEN it is no address
        useSchool(["support": "some text"])
        // THEN
        XCTAssertNil(FaultMail())
    }

    func test_url_shouldSayOnlyWhichAppAndWhichPhone() throws {
        useSchool(["support": testData.address])
        let testee = try XCTUnwrap(FaultMail())

        let url = try XCTUnwrap(testee.url(appName: testData.appName, version: "1.2 (42)", system: "27.2", model: "iPhone17,1"))

        let mail = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(mail.scheme, "mailto")
        XCTAssertEqual(mail.path, testData.address)
        XCTAssertEqual(mail.queryItems, [
            URLQueryItem(name: "subject", value: "Fault in the Some School app"),
            URLQueryItem(name: "body", value: testData.body)
        ])
    }

    func test_url_shouldNotNameThePerson() throws {
        useSchool(["support": testData.address])
        environment.currentSession = .make(userID: "some-id-42", userName: "some person")

        let url = try XCTUnwrap(FaultMail()?.url()).absoluteString

        XCTAssertEqual(url.contains("some-id-42"), false)
        XCTAssertEqual(url.contains("person"), false)
    }
    func test_write_whenThePhoneHasNoMailApp_shouldShowTheAddress() throws {
        useSchool(["support": testData.address])
        let testee = try XCTUnwrap(FaultMail())
        var opened: [String?] = []

        // WHEN the mail opens
        testee.write(from: UIViewController(), env: environment) {
            opened.append($0.scheme)
            $1(true)
        }
        // THEN
        XCTAssertEqual(opened, ["mailto"])
        XCTAssertNil(router.presented)

        // WHEN it does not
        testee.write(from: UIViewController(), env: environment) { $1(false) }
        // THEN
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, testData.address)
        XCTAssertEqual(alert.actions.map(\.title), ["Copy the Address", "Close"])
    }
}
