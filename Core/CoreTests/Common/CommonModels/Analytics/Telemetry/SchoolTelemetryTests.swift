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

final class SchoolTelemetryTests: XCTestCase {

    private static let testData = (
        date: Date.make(year: 2025, month: 9, day: 15),
        notFound: NSError.instructureError("some text", code: HttpError.notFound),
        offline: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet),
        url: URL(string: "https://some.host/api/v1/courses/42/files?some=text")!
    )
    private lazy var testData = Self.testData

    private var receiver: TelemetryReceiverMock!

    override func setUp() {
        super.setUp()
        receiver = .init()
        SchoolTelemetry.receiver = receiver
        Clock.mockNow(testData.date)
        SchoolTelemetry.forgetWhatHappened()
    }

    override func tearDown() {
        SchoolTelemetry.forgetWhatHappened()
        SchoolTelemetry.receiver = nil
        Clock.reset()
        receiver = nil
        super.tearDown()
    }

    // MARK: - Errors that a person sees

    func test_seen_shouldSendThePlaceAndTheCodeButNotTheWords() {
        SchoolTelemetry.seen(.alert, error: testData.notFound)

        XCTAssertEqual(receiver.errors.count, 1)
        XCTAssertEqual(receiver.errors.first?.name, "alert.shown")
        XCTAssertEqual(receiver.errors.first?.fields, ["code": "HTTP 404", "reason": "not found"])
    }

    func test_seen_whenPhoneIsOffline_shouldSendNothing() {
        SchoolTelemetry.seen(.alert, error: testData.offline)

        XCTAssertEqual(receiver.errors.count, 0)
    }

    func test_seen_withoutAnError_shouldUseTheLastFailedRequest() {
        answer(status: 500)
        SchoolTelemetry.seen(.screen)

        XCTAssertEqual(receiver.errors.first?.fields, [
            "code": "HTTP 500", "reason": "server", "method": "GET", "request": "/api/v1/courses/{id}/files", "status": "500"
        ])
    }

    func test_seen_whenTheFailedRequestIsOld_shouldNotUseIt() {
        answer(status: 500)
        Clock.mockNow(testData.date.addingTimeInterval(42))
        SchoolTelemetry.seen(.screen)

        XCTAssertEqual(receiver.errors.first?.fields, ["code": "no code", "reason": "other"])
    }

    func test_showError_shouldReportOnce() {
        ErrorScreen().showError(testData.notFound)
        ErrorScreen().showError(message: "some text")

        XCTAssertEqual(receiver.errors.map(\.name), ["alert.shown", "alert.shown"])
    }

    // MARK: - Hand-in

    func test_handInFailed_shouldReportTheStepAndNotTheAlertAfterIt() {
        SchoolTelemetry.handInFailed(.recording, step: .mediaService, error: testData.notFound, bytes: 2_500_000)
        SchoolTelemetry.seen(.alert, error: testData.notFound)

        let fields = ["kind": "recording", "step": "media service", "size": "1 to 10 MB", "code": "HTTP 404", "reason": "not found"]
        XCTAssertEqual(receiver.errors.map(\.name), ["handin.failed"])
        XCTAssertEqual(receiver.errors.first?.fields, fields)
        XCTAssertEqual(receiver.lines.map(\.name), ["handin.failed"])
        XCTAssertEqual(receiver.lines.first?.fields, fields)
        XCTAssertEqual(receiver.numbers.first?.fields, fields)
    }

    func test_handInFailed_whenPhoneIsOffline_shouldOnlyBeALine() {
        SchoolTelemetry.handInFailed(.photo, step: .fileUpload, error: testData.offline)

        XCTAssertEqual(receiver.errors.count, 0)
        XCTAssertEqual(receiver.lines.first?.fields["reason"], "offline")
    }

    func test_handInDone_shouldMeasureTheTime() {
        SchoolTelemetry.handInStarted(.text)
        Clock.mockNow(testData.date.addingTimeInterval(7))
        SchoolTelemetry.handInDone(.text)

        XCTAssertEqual(receiver.lines.map(\.name), ["handin.started", "handin.done"])
        XCTAssertEqual(receiver.numbers.map(\.name), ["handin.duration"])
        XCTAssertEqual(receiver.numbers.first?.number, 7)
    }

    // MARK: - Login

    func test_loginFailed_whenRefused_shouldBeNoFault() {
        SchoolTelemetry.loginFailed(.loginPage, reason: .refused)

        XCTAssertEqual(receiver.errors.count, 0)
        XCTAssertEqual(receiver.lines.first?.fields["reason"], "refused")
    }

    func test_loginFailed_withAnError_shouldBeAFault() {
        SchoolTelemetry.loginFailed(.token, error: testData.notFound)

        XCTAssertEqual(receiver.errors.first?.name, "login.failed")
        XCTAssertEqual(receiver.errors.first?.fields["step"], "token")
    }

    // MARK: - Requests

    func test_request_whenItFails_shouldSendALineAndTwoNumbers() {
        answer(status: 404)

        XCTAssertEqual(receiver.lines.map(\.name), ["http.failed"])
        XCTAssertEqual(receiver.lines.first?.fields, ["method": "GET", "request": "/api/v1/courses/{id}/files", "status": "404"])
        XCTAssertEqual(receiver.numbers.map(\.name), ["http.failed", "http.duration"])
    }

    func test_request_whenItSucceeds_shouldOnlySendTheTime() {
        answer(status: 200)

        XCTAssertEqual(receiver.lines.count, 0)
        XCTAssertEqual(receiver.numbers.map(\.name), ["http.duration"])
    }

    // MARK: - Settings

    func test_extras_shouldBeOnForTestersOnly_andReplaysInATestVersionOnly() {
        let replays: [SchoolTelemetry.Extra] = SchoolTelemetry.isTestVersion ? [.replays] : []
        XCTAssertEqual(SchoolTelemetry.Extra.allCases.filter { $0.isOn(environment: "owner-test") }, [.logs, .metrics, .profiles] + replays)
        for environment in ["development", "production", "some name", "", nil] {
            XCTAssertEqual(SchoolTelemetry.Extra.allCases.filter { $0.isOn(environment: environment) }, [])
        }
    }

    func test_screenRecording_shouldBeOffInEachEnvironment() {
        for environment in ["development", "owner-test", "production", "some name"] {
            XCTAssertEqual(SchoolTelemetry.recordsTheScreen(environment: environment), false, environment)
        }
    }

    // MARK: - When no pictures are made

    func test_stops_atTheStart_shouldWaitForTheTestSchool() {
        XCTAssertEqual(SchoolTelemetry.Stops().isEmpty, false)
    }

    func test_stops_whenEachReasonEnded_shouldBeEmpty() {
        var testee = SchoolTelemetry.Stops()
        testee.add(.typing)

        end(.typing, in: &testee)
        XCTAssertEqual(testee.isEmpty, false)

        end(.notAtTheTestSchool, in: &testee)
        XCTAssertEqual(testee.isEmpty, true)
    }

    func test_stops_whenAReasonCameAgain_shouldNotEndWithTheOldOne() {
        var testee = SchoolTelemetry.Stops()
        end(.notAtTheTestSchool, in: &testee)
        testee.add(.typing)
        let old = testee.number(of: .typing) ?? 0
        testee.add(.typing)

        testee.remove(.typing, number: old)

        XCTAssertEqual(testee.isEmpty, false)
    }

    // MARK: - Private helpers

    private func end(_ reason: SchoolTelemetry.NoPictures, in stops: inout SchoolTelemetry.Stops) {
        stops.remove(reason, number: stops.number(of: reason) ?? 0)
    }

    private func answer(status: Int) {
        let request = SchoolTelemetry.request(URLRequest(url: testData.url))
        request.finish(response: HTTPURLResponse(url: testData.url, statusCode: status, httpVersion: nil, headerFields: nil), error: nil)
    }
}

private final class ErrorScreen: ErrorViewController {
    func showAlert(title: String?, message: String?) {}
}

final class TelemetryReceiverMock: TelemetryReceiver {
    var errors: [(name: String, fields: [String: String])] = []
    var lines: [(name: String, fields: [String: String])] = []
    var numbers: [(name: String, number: Double?, fields: [String: String])] = []

    func seen(_ place: String, _ fields: [String: String]) {
        errors.append((place, fields))
    }

    func log(_ name: String, _ fields: [String: String]) {
        lines.append((name, fields))
    }

    func metric(_ name: String, number: Double?, _ fields: [String: String]) {
        numbers.append((name, number, fields))
    }
}
