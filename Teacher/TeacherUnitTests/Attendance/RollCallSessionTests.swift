//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

final class RollCallSessionTests: TeacherTestCase {

    private static let testData = (
        courseID: "42",
        toolID: "7",
        section: "13",
        date: Date.make(year: 2026, month: 10, day: 5)
    )
    private lazy var testData = Self.testData

    private var testee: RollCallSession!

    override func setUp() {
        super.setUp()
        testee = .init(context: .course(testData.courseID), toolID: testData.toolID, env: environment)
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    // MARK: - Opening

    func test_open_whenCanvasDoesNotKnowTheTool_shouldFail() {
        mockTools([])

        XCTAssertEqual(fetchGroups(), .failure(.failed))
        XCTAssertEqual(isClosed, true)
    }

    func test_open_whenCanvasGivesNoLaunchURL_shouldFail() {
        mockTools([
            .init(id: testData.toolID, context_name: nil, context_id: nil, course_navigation: nil, name: nil, url: .make("https://some.domain.com:8443/launch"))
        ])

        XCTAssertEqual(fetchGroups(), .failure(.failed))
        XCTAssertEqual(testee.baseURL, .make("https://some.domain.com:8443"))
        XCTAssertEqual(isClosed, true)
    }

    func test_launch_whenPageHasSecurityCode_shouldUseItForTheRequests() {
        launch(page: "<meta name=\"csrf-token\" content=\"some code\">")

        waitUntil(30, shouldFail: true) { api(of: testee) != nil }
        XCTAssertEqual(api(of: testee)?.urlSession.configuration.httpAdditionalHeaders?["X-CSRF-Token"] as? String, "some code")
    }

    func test_launch_whenPageHasNoSecurityCode_shouldFail() {
        launch(page: "<pre>some error</pre>")

        waitUntil(30, shouldFail: true) { isClosed }
    }

    // MARK: - Answers of the server

    func test_request_whenServerRefuses_shouldBeRefusedAndStayOpen() {
        open()
        mock("/courses/42/sections", data: Data("{\"error\": \"refused\"}".utf8), code: 403)

        XCTAssertEqual(fetchGroups(), .failure(.refused))
        XCTAssertEqual(isClosed, false)
    }

    func test_request_whenServerHasAFault_shouldFailAndStayOpen() {
        open()
        mock("/courses/42/sections", data: Data("{\"error\": \"canvas_unavailable\"}".utf8), code: 503)

        XCTAssertEqual(fetchGroups(), .failure(.failed))
        XCTAssertEqual(isClosed, false)
    }

    func test_request_whenServerForgotTheSession_shouldOpenAgain() {
        // WHEN the server says it
        open()
        mock("/courses/42/sections", data: Data("{\"error\": \"open_again\"}".utf8), code: 403)
        mockTools([])
        // THEN it opens again, and that fails here because Canvas has no tool
        XCTAssertEqual(fetchGroups(), .failure(.failed))
        XCTAssertEqual(isClosed, true)

        // WHEN the security code is old
        open()
        mock("/courses/42/sections", data: Data("<html>".utf8), code: 422)
        // THEN
        XCTAssertEqual(fetchGroups(), .failure(.failed))
        XCTAssertEqual(isClosed, true)

        // WHEN a value is wrong
        open()
        mock("/courses/42/sections", data: Data("{\"errors\": {}}".utf8), code: 422)
        // THEN
        XCTAssertEqual(fetchGroups(), .failure(.failed))
        XCTAssertEqual(isClosed, false)
    }

    // MARK: - Requests

    func test_fetchGroups() {
        open()
        mock("/courses/42/sections", data: Data("[{\"id\": \"13\", \"name\": \"some group\", \"day_starts_at\": \"10:00\"}]".utf8))

        XCTAssertEqual(fetchGroups(), .success([.init(id: "13", name: "some group")]))
    }

    func test_fetchStatuses() {
        open()
        mock("/statuses?section_id=13&class_date=2026-10-05", data: encoded([Status.make(studentID: "2"), Status.make(studentID: "3")]))

        var result: Result<[Status], RollCallError>?
        testee.fetchStatuses(section: testData.section, date: testData.date) { result = $0 }

        XCTAssertEqual(try? result?.get().map(\.studentID), ["2", "3"])
    }

    func test_updateStatus_shouldGiveTheMarkOfTheServer() {
        open()

        // WHEN the student has no mark yet
        mock("/statuses", method: "POST", data: encoded(Status.make(id: "9", attendance: .late)))
        // THEN
        XCTAssertEqual(update(.make(id: nil, attendance: .late))?.id, "9")

        // WHEN the mark changes
        mock("/statuses/9", method: "PUT", data: encoded(Status.make(id: "9", attendance: .present)))
        // THEN
        XCTAssertEqual(update(.make(id: "9", attendance: .present))?.attendance, .present)

        // WHEN another phone cleared the mark that changes
        mock("/statuses/9", method: "PUT", data: Data(), code: 404)
        mock("/statuses", method: "POST", data: encoded(Status.make(id: "10", attendance: .present)))
        // THEN
        XCTAssertEqual(update(.make(id: "9", attendance: .present))?.id, "10")

        // WHEN the mark is taken away
        mock("/statuses/9", method: "DELETE", data: encoded(Status.make(id: "9", attendance: .present)))
        let cleared = update(.make(id: "9", attendance: nil))
        // THEN
        XCTAssertNotNil(cleared)
        XCTAssertEqual(cleared?.id, nil)
        XCTAssertEqual(cleared?.attendance, nil)

        // WHEN another phone took it away already
        mock("/statuses/9", method: "DELETE", data: Data(), code: 404)
        // THEN
        XCTAssertNotNil(update(.make(id: "9", attendance: nil)))

        // WHEN it can not be taken away
        mock("/statuses/9", method: "DELETE", data: Data("{\"error\": \"refused\"}".utf8), code: 403)
        // THEN
        XCTAssertNil(update(.make(id: "9", attendance: nil)))
    }

    func test_markRestAsPresent_shouldSendTheGroupAndTheDay() {
        open()
        var body: [String: String]?
        let answer = encoded([Status.make(attendance: .present)])
        api.mock(withData: request("/statuses/mark_rest", method: "POST")) { request in
            body = request.httpBody.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
            return (answer, nil, nil)
        }

        var result: Result<[Status], RollCallError>?
        testee.markRestAsPresent(section: testData.section, date: testData.date) { result = $0 }

        XCTAssertEqual(body, ["section_id": "13", "class_date": "2026-10-05"])
        XCTAssertEqual(try? result?.get().map(\.attendance), [.present])
    }

    // MARK: - Private helpers

    private var isClosed: Bool {
        if case .closed = testee.state { true } else { false }
    }

    private func api(of session: RollCallSession) -> API? {
        if case .active(let api) = session.state { api } else { nil }
    }

    private func open() {
        testee.baseURL = .make("https://some.domain.com")
        testee.finishOpening(.success(API()))
    }

    private func launch(page: String) {
        let page = URL(string: "data:text/html;base64,\(Data(page.utf8).base64EncodedString())")!
        let request = GetSessionlessLaunchURLRequest(
            context: .course(testData.courseID),
            id: testData.toolID,
            url: nil,
            assignmentID: nil,
            moduleItemID: nil,
            launchType: .course_navigation,
            resourceLinkLookupUUID: nil
        )
        api.mock(request, value: .make(url: page))
        testee.fetchLaunchURL(address: URL(string: "data:text/plain,")!)
    }

    private func mockTools(_ tools: [CourseNavigationTool]) {
        api.mock(GetCourseNavigationToolsRequest(courseContextsCodes: ["course_42"]), value: tools)
    }

    private func request(_ path: String, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: URL(string: path, relativeTo: testee.baseURL)!)
        request.httpMethod = method
        return request
    }

    private func mock(_ path: String, method: String = "GET", data: Data?, code: Int = 200) {
        let request = request(path, method: method)
        api.mock(request, data: data, response: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil))
    }

    private func encoded<T: Encodable>(_ value: T) -> Data? {
        try? testee.encoder.encode(value)
    }

    private func fetchGroups() -> Result<[AttendanceGroup], RollCallError>? {
        var result: Result<[AttendanceGroup], RollCallError>?
        testee.fetchGroups { result = $0 }
        waitUntil(5, shouldFail: true) { result != nil }
        return result
    }

    private func update(_ status: Status) -> Status? {
        var result: Result<Status, RollCallError>?
        testee.updateStatus(status) { result = $0 }
        return try? result?.get()
    }
}
