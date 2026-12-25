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

/// scripts/telemetry-check has the same checks and more, because it runs before each build and needs no simulator.
final class TelemetryScrubberTests: XCTestCase {

    private static let testData = (
        privateFields: [
            "name": "some name", "kind": "some name", "reason": "some text", "request": "/courses/42/files/some-file",
            "screen": "/courses/42", "source": "some name", "size": "42", "status": "some text", "code": "some text 42",
            "step": "some text", "seconds": "42", "role": "some name", "version": "some text", "method": "some text",
            "user.id": "some id", "user.name": "some name", "user.email": "some@email"
        ],
        handIn: ["kind": "recording", "step": "media service", "code": "HTTP 404", "reason": "not found", "size": "1 to 10 MB"]
    )
    private lazy var testData = Self.testData

    // MARK: - The list

    func test_allowed_withPrivateValues_shouldDropThemAll() {
        for name in ["app.start", "login.failed", "screen.open", "http.failed", "handin.started", "recording.stopped", "push.opened"] {
            XCTAssertEqual(TelemetryScrubber.allowed(name, testData.privateFields, as: .log), [:], name)
        }
        for place in TelemetryScrubber.Place.allCases {
            XCTAssertEqual(TelemetryScrubber.allowed(place.rawValue, testData.privateFields, as: .error), [:], place.rawValue)
        }
        for name in ["screen.open", "http.duration", "http.failed", "memory.footprint", "handin.duration", "handin.failed", "recording.seconds"] {
            XCTAssertEqual(TelemetryScrubber.allowed(name, testData.privateFields, as: .metric), [:], name)
        }
    }

    func test_allowed_whenNameIsNotOnTheList_shouldBeNil() {
        for signal in TelemetryScrubber.Signal.allCases {
            XCTAssertEqual(TelemetryScrubber.allowed("some text", [:], as: signal), nil)
        }
        XCTAssertEqual(TelemetryScrubber.allowed("login.done", [:], as: .error), nil)
        XCTAssertEqual(TelemetryScrubber.allowed("login.done", [:], as: .metric), nil)
    }

    func test_allowed_withSameName_shouldHaveTheSameFieldsForEachSignal() {
        for signal in TelemetryScrubber.Signal.allCases {
            XCTAssertEqual(TelemetryScrubber.allowed("handin.failed", testData.handIn, as: signal), testData.handIn)
        }
    }

    // MARK: - Pictures of the screen

    func test_mayRecordTheScreen_whenNoSystemIsProven_shouldBeFalse() {
        for environment in ["owner-test", "development", "production", "some text", "", nil] {
            XCTAssertEqual(TelemetryScrubber.mayRecordTheScreen(environment: environment, system: 26), false)
        }
    }

    func test_isTestSchool_shouldBeTrueOnlyForTheSameServer() {
        XCTAssertEqual(TelemetryScrubber.isTestSchool(host: "some.host", testSchool: "some.host"), true)
        XCTAssertEqual(TelemetryScrubber.isTestSchool(host: "other.host", testSchool: "some.host"), false)
        XCTAssertEqual(TelemetryScrubber.isTestSchool(host: nil, testSchool: "some.host"), false)
        XCTAssertEqual(TelemetryScrubber.isTestSchool(host: "some.host", testSchool: nil), false)
        XCTAssertEqual(TelemetryScrubber.isTestSchool(host: "", testSchool: ""), false)
    }

    // MARK: - Codes

    func test_code() {
        XCTAssertEqual(TelemetryScrubber.code(domain: "com.instructure", code: HttpError.notFound), "HTTP 404")
        XCTAssertEqual(TelemetryScrubber.code(domain: "com.instructure", code: 42), "message of the app")
        XCTAssertEqual(TelemetryScrubber.code(domain: NSURLErrorDomain, code: -1001), "NSURLErrorDomain -1001")
        XCTAssertEqual(TelemetryScrubber.code(domain: "some domain", code: 42), "other error")
    }

    func test_code_shouldKnowTheNamesOfTheErrorsInTheApp() {
        let unauthorized = APIError.unauthorized(localizedMessage: "some text") as NSError
        XCTAssertEqual(TelemetryScrubber.code(domain: unauthorized.domain, code: unauthorized.code), "HTTP 401")

        let invalidGrant = APIError.invalidGrant(message: "some text") as NSError
        XCTAssertEqual(TelemetryScrubber.code(domain: invalidGrant.domain, code: invalidGrant.code), "Core.APIError 1")
    }

    func test_isFault() {
        XCTAssertEqual(TelemetryScrubber.isFault(code: "NSURLErrorDomain -1009"), false)
        XCTAssertEqual(TelemetryScrubber.isFault(code: "NSURLErrorDomain -999"), false)
        XCTAssertEqual(TelemetryScrubber.isFault(code: "NSURLErrorDomain -1001"), true)
        XCTAssertEqual(TelemetryScrubber.isFault(code: "HTTP 500"), true)
    }

    // MARK: - Names

    func test_titleAndFingerprint() {
        XCTAssertEqual(TelemetryScrubber.title("handin.failed", testData.handIn), "handin.failed recording, media service: HTTP 404")
        XCTAssertEqual(TelemetryScrubber.fingerprint("handin.failed", testData.handIn), ["handin.failed", "recording", "media service", "HTTP 404"])
    }

    func test_source() {
        XCTAssertEqual(TelemetryScrubber.source("CoreHostingController<PageEditorView>"), "PageEditorView")
        XCTAssertEqual(TelemetryScrubber.source("Core/PageEditorView.swift"), "PageEditorView")
        XCTAssertEqual(TelemetryScrubber.source("some name"), nil)
    }

    func test_pushKind() {
        XCTAssertEqual(TelemetryScrubber.pushKind(route: "/courses/42/assignments/7/submissions/3"), "submission")
        XCTAssertEqual(TelemetryScrubber.pushKind(route: "/some-name"), "other")
    }

    func test_handInKind() {
        XCTAssertEqual(TelemetryScrubber.HandInKind(fileExtension: "M4A"), .recording)
        XCTAssertEqual(TelemetryScrubber.HandInKind(fileExtension: "heic"), .photo)
        XCTAssertEqual(TelemetryScrubber.HandInKind(fileExtension: "some"), .file)
    }
}
