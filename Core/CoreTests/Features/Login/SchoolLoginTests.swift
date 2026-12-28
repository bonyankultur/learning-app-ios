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

final class SchoolLoginTests: CoreTestCase {

    func test_forgetOtherServers_shouldAlsoDeleteTheirOfflineFiles() throws {
        let testee = try XCTUnwrap(SchoolLogin(values: ["host": "school.example.com", "clientID": "some id", "clientSecret": "some value"]))
        let own = LoginSession.make(baseURL: try XCTUnwrap(URL(string: "https://school.example.com")), userID: "7")
        let other = LoginSession.make(baseURL: try XCTUnwrap(URL(string: "https://other.example.com")), userID: "7")
        LoginSession.clearAll()
        for session in [own, other] {
            LoginSession.add(session)
            try FileManager.default.createDirectory(at: offlineFolder(of: session), withIntermediateDirectories: true)
        }
        addTeardownBlock { [own, other].forEach { try? FileManager.default.removeItem(at: self.offlineFolder(of: $0)) } }

        testee.forgetOtherServers()

        waitUntil(5) { !exists(other) }
        XCTAssertEqual(exists(other), false)
        XCTAssertEqual(exists(own), true)
        XCTAssertEqual(LoginSession.sessions, [own])
    }

    // MARK: - What the school offers

    func test_offers_whenTheSettingsSayNothing_shouldBeAll() {
        // WHEN there is no school
        XCTAssertEqual(SchoolLogin.servesPupils, true)
        XCTAssertEqual(SchoolLogin.offersCallHome, true)

        // WHEN
        useSchool()
        // THEN
        XCTAssertEqual(SchoolLogin.current?.host, "school.example.com")
        XCTAssertEqual(SchoolLogin.servesPupils, true)
        XCTAssertEqual(SchoolLogin.offersCallHome, true)
        XCTAssertEqual(SchoolLogin.current?.supportAddress, nil)
    }

    func test_sourceURL() {
        useSchool(["source": "https://example.com/source"])
        XCTAssertEqual(SchoolLogin.current?.sourceURL, URL(string: "https://example.com/source"))

        useSchool([:])
        XCTAssertEqual(SchoolLogin.current?.sourceURL, nil)
    }

    func test_sourceURL_withAPlaceForTheVersion_shouldLeadToThisVersion() throws {
        let address = "https://example.com/source/tree/v{version}"
        XCTAssertEqual(SchoolLogin.sourceURL(address, version: "4.2"), URL(string: "https://example.com/source/tree/v4.2"))
        XCTAssertEqual(SchoolLogin.sourceURL("https://example.com/source", version: "4.2"), URL(string: "https://example.com/source"))
        // Nobody knows which code it is then
        XCTAssertEqual(SchoolLogin.sourceURL(address, version: nil), nil)
        XCTAssertEqual(SchoolLogin.sourceURL("https://example.com/source", version: nil), URL(string: "https://example.com/source"))

        // WHEN the school has such an address
        useSchool(["source": address])
        // THEN
        let version = try XCTUnwrap(SchoolLogin.appVersion)
        XCTAssertEqual(SchoolLogin.current?.sourceURL, URL(string: "https://example.com/source/tree/v\(version)"))
    }

    func test_offers_whenOnlyTeachersHaveALogin_shouldHaveCallHomeOnlyIfTheSettingsSayIt() {
        // WHEN
        useSchool(["pupils": false])
        // THEN
        XCTAssertEqual(SchoolLogin.servesPupils, false)
        XCTAssertEqual(SchoolLogin.offersCallHome, false)

        // WHEN
        useSchool(["pupils": false, "callHome": true])
        // THEN
        XCTAssertEqual(SchoolLogin.servesPupils, false)
        XCTAssertEqual(SchoolLogin.offersCallHome, true)

        // WHEN
        useSchool(["callHome": false])
        // THEN
        XCTAssertEqual(SchoolLogin.servesPupils, true)
        XCTAssertEqual(SchoolLogin.offersCallHome, false)
    }

    // MARK: - Private helpers

    private func offlineFolder(of session: LoginSession) -> URL {
        URL.Directories.documents.appendingPathComponent("\(session.uniqueID)/Offline", isDirectory: true)
    }

    private func exists(_ session: LoginSession) -> Bool {
        FileManager.default.fileExists(atPath: offlineFolder(of: session).path)
    }
}
