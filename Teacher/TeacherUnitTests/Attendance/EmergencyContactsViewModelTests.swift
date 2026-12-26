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
@testable import Teacher
import TestsFoundation
import XCTest

final class EmergencyContactsViewModelTests: TeacherTestCase {

    private static let testData = (
        path: "/courses/42/students/4711/emergency_contacts",
        contact: EmergencyContact(order: 1, name: "name 1", relation: "mother", mobile: "+46701740605"),
        answer: Data("""
            {"emergency_contacts": [{"order": 1, "name": "name 1", "relation": "mother", "mobile": "+46701740605"}]}
        """.utf8)
    )
    private lazy var testData = Self.testData

    private var testee: EmergencyContactsViewModel!
    private var session: RollCallSession!
    private var receiver: TelemetryReceiverMock!
    private var isOffline = false

    override func setUp() {
        super.setUp()
        receiver = .init()
        SchoolTelemetry.receiver = receiver
        SchoolTelemetry.forgetWhatHappened()
        session = .init(context: .course("42"), toolID: "7", env: environment)
        session.baseURL = .make("https://some.domain.com")
        session.finishOpening(.success(API()))
        testee = .init(pupil: .init(id: "4711", name: "first last"), session: session) { [weak self] in self?.isOffline == true }
    }

    override func tearDown() {
        testee = nil
        session = nil
        SchoolTelemetry.forgetWhatHappened()
        SchoolTelemetry.receiver = nil
        receiver = nil
        super.tearDown()
    }

    // MARK: - States

    func test_contacts_shouldBeAskedForOnlyWhenThePageOpens() {
        var askCount = 0
        api.mock(withData: request) { [testData] request in
            askCount += 1
            return (testData.answer, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil), nil)
        }
        XCTAssertEqual(testee.state, .loading)
        XCTAssertEqual(askCount, 0)

        testee.pageDidAppear()
        testee.pageDidAppear()

        XCTAssertEqual(testee.state, .contacts([testData.contact]))
        XCTAssertEqual(askCount, 1)
    }

    func test_problem_whenThereAreNoContacts() {
        mock(Data("{\"emergency_contacts\": []}".utf8))

        testee.pageDidAppear()

        XCTAssertEqual(testee.state, .problem(.noContacts(firstName: "first")))
        XCTAssertEqual(receiver.errors.count, 0)
    }

    func test_problem_whenTheTeacherIsRefused() {
        mock(Data("{\"error\": \"refused\"}".utf8), code: 403)

        testee.pageDidAppear()

        XCTAssertEqual(testee.state, .problem(.refused(firstName: "first")))
    }

    func test_problem_whenTheServerHasAFaultOrIsOlder() {
        for code in [503, 404] {
            mock(nil, code: code)

            testee.load()

            XCTAssertEqual(testee.state, .problem(.failed))
        }
    }

    func test_problem_whenThereIsNoInternet_shouldLoadAgainLater() {
        isOffline = true
        api.mock(request, data: nil, error: URLError(.notConnectedToInternet))

        // WHEN
        testee.pageDidAppear()
        // THEN
        XCTAssertEqual(testee.state, .problem(.offline))

        // WHEN
        isOffline = false
        mock(testData.answer)
        testee.load()
        // THEN
        XCTAssertEqual(testee.state, .contacts([testData.contact]))
    }

    func test_problemText() {
        let problems: [CallHomeProblem] = [.noContacts(firstName: "first"), .offline, .refused(firstName: "first"), .failed, .noPupils]

        XCTAssertEqual(problems.map(\.text), [
            "There are no contacts for first.",
            "The contacts can not be shown without the internet.",
            "You can not see the contacts for first.",
            "The contacts could not be loaded.",
            "There are no students in this group."
        ])
        XCTAssertEqual(problems.map(\.canTryAgain), [false, true, false, true, false])
    }

    // MARK: - Wait

    func test_wait_shouldBeLongAfterItsLimit() {
        let testee = CallHomeWait(limit: 0.1)
        testee.start()
        XCTAssertEqual(testee.isLong, false)

        waitUntil(5, shouldFail: true) { testee.isLong }

        // WHEN the answer has come
        testee.stop()
        XCTAssertEqual(testee.isLong, false)
    }

    func test_wait_whenTheAnswerComesInTime_shouldNotBecomeLong() {
        let testee = CallHomeWait(limit: 0.1)
        testee.start()

        testee.stop()

        waitUntil(0.5) { testee.isLong }
        XCTAssertEqual(testee.isLong, false)
    }

    // MARK: - Private

    func test_contacts_whenTheTeacherGoesFromOnePupilToAnother_shouldBeThoseOfTheSecond() {
        let first = mock(testData.answer)
        first.suspend()
        let list = AttendanceViewModel(session: session)
        testee = list.makeContacts(of: .init(id: "4711", name: "first last"))
        testee.pageDidAppear()
        testee.pageDidDisappear()

        // WHEN
        let next = list.makeContacts(of: .init(id: "4712", name: "other last"))
        let request = URLRequest(url: URL(string: "/courses/42/students/4712/emergency_contacts", relativeTo: session.baseURL)!)
        api.mock(request, data: Data("{\"emergency_contacts\": []}".utf8))
        next.pageDidAppear()
        first.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(next.state, .problem(.noContacts(firstName: "other")))
        XCTAssertEqual(testee.state, .loading)
    }

    func test_contacts_whenThePageCloses_shouldBeForgotten() {
        mock(testData.answer)
        testee.pageDidAppear()

        testee.pageDidDisappear()

        XCTAssertEqual(testee.state, .loading)
    }

    func test_contacts_whenTheyComeAfterThePageHasClosed_shouldNotBeKept() {
        let answer = mock(testData.answer)
        answer.suspend()
        testee.pageDidAppear()
        testee.pageDidDisappear()

        answer.resume()
        drainMainQueue()

        XCTAssertEqual(testee.state, .loading)
    }

    func test_reports_shouldNotSayWhoseContactsTheyAre() {
        mock(testData.answer, code: 500)

        testee.pageDidAppear()

        XCTAssertEqual(receiver.errors.map { $0.fields["step"] }, ["attendance contacts"])
        XCTAssertEqual(receiver.errors.first?.fields["source"], "EmergencyContactsViewModel")
        XCTAssertEqual(receiver.logs.isEmpty, false)
        let sent = (receiver.errors + receiver.logs).flatMap(\.fields.values).joined(separator: " ")
        for secret in ["4711", "42", "first", "name 1", "46701740605"] {
            XCTAssertEqual(sent.contains(secret), false, secret)
        }
    }

    // MARK: - Private helpers

    private var request: URLRequest { URLRequest(url: URL(string: testData.path, relativeTo: session.baseURL)!) }

    @discardableResult
    private func mock(_ data: Data?, code: Int = 200) -> APIMock {
        api.mock(request, data: data, response: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil))
    }
}
