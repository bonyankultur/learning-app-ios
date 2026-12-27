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
import Foundation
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
        Clock.reset()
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
        mockTools([tool])

        XCTAssertEqual(fetchGroups(), .failure(.failed))
        XCTAssertEqual(isClosed, true)
    }

    func test_open_shouldSendTheFormOfCanvasAndUseTheSecurityCode() {
        mockTools([tool])
        mockLaunch()
        var form: String?
        api.mock(withData: formRequest) { [securityPage, firstPage] request in
            form = request.httpBody.map { String(decoding: $0, as: UTF8.self) }
            return (securityPage, firstPage, nil)
        }
        testee.baseURL = nil

        testee.fetchGroups { _ in }
        waitUntil(5, shouldFail: true) { openAPI != nil }

        XCTAssertEqual(form, "some_field=a%26b")
        XCTAssertEqual(testee.baseURL, .make("https://some.domain.com:8443"))
        XCTAssertEqual(openAPI?.urlSession.configuration.httpAdditionalHeaders?["X-CSRF-Token"] as? String, "some code")
        // An answer can have the phone numbers of a family
        XCTAssertEqual(openAPI?.urlSession.configuration.urlCache, nil)
    }

    func test_open_whenFormIsForAnotherServer_shouldNotSendIt() {
        mockTools([tool])
        mockLaunch(action: "https://another.domain.com/launch")

        XCTAssertEqual(fetchGroups(), .failure(.failed))
        XCTAssertEqual(isClosed, true)
    }

    func test_open_whenToolDoesNotOpen_shouldFail() {
        mockTools([tool])
        mockLaunch()

        // WHEN its page has no security code
        api.mock(formRequest, data: Data("<pre>some error</pre>".utf8), response: firstPage)
        // THEN
        XCTAssertEqual(fetchGroups(), .failure(.failed))
        XCTAssertEqual(isClosed, true)

        // WHEN the way ends on another server
        api.mock(formRequest, data: securityPage, response: response(url: "https://another.domain.com/login"))
        // THEN
        XCTAssertEqual(fetchGroups(), .failure(.failed))
        XCTAssertEqual(isClosed, true)
    }

    // MARK: - Kept session

    func test_kept_shouldGiveTheSameSessionForTheSameClassOnly() {
        testee = kept()

        XCTAssertEqual(kept() === testee, true)
        XCTAssertEqual(kept(courseID: "43") === testee, false)
    }

    func test_kept_whenPersonChanges_shouldBeDropped() {
        // WHEN another person logs in
        testee = kept()
        environment.currentSession = .make(userID: "77")
        // THEN
        XCTAssertEqual(kept() === testee, false)

        // WHEN the server is another one
        testee = kept()
        environment.currentSession = .make(baseURL: .make("https://another.domain.com"), userID: "77")
        // THEN
        XCTAssertEqual(kept() === testee, false)

        // WHEN the person leaves, and comes back
        testee = kept()
        let person = environment.currentSession
        environment.currentSession = nil
        environment.currentSession = person
        // THEN
        XCTAssertEqual(kept() === testee, false)
    }

    func test_open_whenPersonChanged_shouldFail() {
        mockTools([tool])
        mockLaunch()
        api.mock(formRequest, data: securityPage, response: firstPage)

        environment.currentSession = .make(userID: "77")

        XCTAssertEqual(fetchGroups(), .failure(.failed))
        XCTAssertEqual(isClosed, true)
    }

    func test_prepare_shouldOpenWithTheGivenAddressAndKnowTheGroups() {
        mockLaunch()
        api.mock(formRequest, data: securityPage, response: firstPage)
        let groups = URL(string: "https://some.domain.com:8443/courses/42/sections")!
        api.mock(URLRequest(url: groups), data: Data("[{\"id\": \"13\", \"name\": \"some group\"}]".utf8))

        testee.prepare(toolURL: tool.url)
        waitUntil(5, shouldFail: true) { testee.knownGroups != nil }

        XCTAssertEqual(testee.knownGroups, [.init(id: "13", name: "some group")])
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

    func test_updateStatus_whenAMarkWithoutItsNumberIsTakenAway_shouldAskTheListForIt() {
        open()
        let unknown = Status.make(id: nil, studentID: "2", sectionID: "13", date: testData.date, attendance: nil)
        let list = "/statuses?section_id=13&class_date=2026-10-05"
        var deleteCount = 0
        api.mock(withData: request("/statuses/9", method: "DELETE")) { _ in
            deleteCount += 1
            return (Data("{}".utf8), nil, nil)
        }

        // WHEN the server has the lost mark
        mock(list, data: encoded([Status.make(id: "8", studentID: "3", attendance: .late), Status.make(id: "9", studentID: "2", attendance: .absent)]))
        // THEN
        XCTAssertEqual(update(unknown, lost: [.init(attendance: .absent)])?.attendance, nil)
        XCTAssertEqual(deleteCount, 1)

        // WHEN it has the mark of another teacher
        XCTAssertEqual(update(unknown, lost: [.init(attendance: .late)])?.attendance, .absent)
        // THEN
        XCTAssertEqual(deleteCount, 1)

        // WHEN it has none
        mock(list, data: encoded([Status.make(id: nil, studentID: "2")]))
        // THEN
        XCTAssertNotNil(update(unknown))
        XCTAssertEqual(deleteCount, 1)

        // WHEN the list does not come
        mock(list, data: Data(), code: 500)
        // THEN
        XCTAssertNil(update(unknown))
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

    // MARK: - Active days

    func test_fetchMarkedDays() {
        open()

        // WHEN
        mock("/sections/13/marked_days", data: Data("[\"2026-09-27\", \"2026-10-04\"]".utf8))
        // THEN
        XCTAssertEqual(fetchMarkedDays(), .success([.init(year: 2026, month: 9, day: 27), .init(year: 2026, month: 10, day: 4)]))

        // WHEN there are no marks
        mock("/sections/13/marked_days", data: Data("[]".utf8))
        // THEN
        XCTAssertEqual(fetchMarkedDays(), .success([]))

        // WHEN one day can not be read
        mock("/sections/13/marked_days", data: Data("[\"2026-09-27\", \"some text\"]".utf8))
        // THEN
        XCTAssertEqual(fetchMarkedDays(), .failure(.failed))
    }

    func test_fetchActiveDays_shouldBeAtThePlaceOfTheClass() {
        open()
        // It is Monday the 5th in Auckland already.
        let sundayInTheEvening = ISO8601DateFormatter().date(from: "2026-10-04T21:00:00Z")
        api.mock(GetCourseRequest(courseID: testData.courseID, include: []), value: .make(time_zone: "Pacific/Auckland"))
        mockEvents([.make(start_at: sundayInTheEvening, context_code: "course_section_13")])
        mock("/sections/13/marked_days", data: Data("[\"2026-09-27\"]".utf8))

        XCTAssertEqual(fetchActiveDays(), .only(
            lessons: [.init(year: 2026, month: 10, day: 5)],
            marked: [.init(year: 2026, month: 9, day: 27)]
        ))
    }

    func test_fetchActiveDays_whenAnAnswerIsMissing_shouldBeAllDays() {
        open()
        let lesson = APICalendarEvent.make(start_at: testData.date, context_code: "course_42")
        mockEvents([lesson])
        mock("/sections/13/marked_days", data: Data("[]".utf8))

        // WHEN the place of the class is not known
        XCTAssertEqual(fetchActiveDays(), .all)

        // WHEN the server does not know the question
        api.mock(GetCourseRequest(courseID: testData.courseID, include: []), value: .make(time_zone: "Europe/Stockholm"))
        mock("/sections/13/marked_days", data: Data("{}".utf8), code: 404)
        // THEN
        XCTAssertEqual(fetchActiveDays(), .all)

        // WHEN Canvas gives no events
        mock("/sections/13/marked_days", data: Data("[]".utf8))
        mockEvents(nil)
        // THEN
        XCTAssertEqual(fetchActiveDays(), .all)
    }

    // MARK: - Marks on their way

    func test_rowDidFinish_whenAnotherRowHasANewerChoiceForTheStudent_shouldKeepThatOne() {
        open()
        testee.showOnOtherPage = { _ in }
        mock("/statuses", method: "POST", data: Data(), code: 500)
        let key = AttendanceMarkKey(studentID: "2", day: "2026-10-05")
        let rows = (1...2).map { _ in
            AttendanceRowViewModel(status: .make(id: nil, studentID: "2"), key: key, session: testee, haptics: AttendanceHapticsLive(prepare: {}, play: { _ in }))
        }
        rows[0].choose(.init(attendance: .absent))
        rows[1].choose(.init(attendance: .late))

        // WHEN
        rows[0].sendWaitingMark()
        drainMainQueue()
        // THEN
        XCTAssertEqual(rows[0].hasFailed, true)
        XCTAssertEqual(testee.rowOnItsWay(key) === rows[1], true)
        XCTAssertEqual(testee.hasUnsavedMark(key), false)

        // WHEN
        rows[1].sendWaitingMark()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.rowOnItsWay(key) == nil, true)
        XCTAssertEqual(testee.hasUnsavedMark(key), true)
    }

    // MARK: - Emergency contacts

    func test_fetchEmergencyContacts_shouldGiveThemInTheOrderOfTheServer() {
        open()
        mock("/courses/42/students/4711/emergency_contacts", data: Data("""
            {"emergency_contacts": [
                {"order": 2, "name": "name 2", "relation": "grandparent", "mobile": "+46701740615"},
                {"order": 1, "name": "name 1", "relation": "mother", "mobile": "+46701740605"}
            ]}
        """.utf8))
        var result: Result<[EmergencyContact], RollCallError>?

        testee.fetchEmergencyContacts(studentID: "4711") { result = $0 }

        XCTAssertEqual(try? result?.get(), [
            .init(order: 1, name: "name 1", relation: "mother", mobile: "+46701740605"),
            .init(order: 2, name: "name 2", relation: "grandparent", mobile: "+46701740615")
        ])
    }

    func test_fetchEmergencyContacts_whenServerForgotTheSession_shouldOpenItAgainOnce() {
        let answer = Data("{\"emergency_contacts\": []}".utf8)
        for (answers, expected) in [([openAgain, answer], .success([])), ([openAgain, openAgain], .failure(.failed))]
            as [([Data], Result<[EmergencyContact], RollCallError>)] {
            mockTools([tool])
            mockLaunch()
            api.mock(formRequest, data: securityPage, response: firstPage)
            open()
            var askCount = 0
            let request = request("/courses/42/students/4711/emergency_contacts")
            api.mock(withData: request) { [openAgain] _ in
                defer { askCount += 1 }
                let data = answers[min(askCount, 1)]
                return (data, HTTPURLResponse(url: request.url!, statusCode: data == openAgain ? 403 : 200, httpVersion: nil, headerFields: nil), nil)
            }
            var result: Result<[EmergencyContact], RollCallError>?

            testee.fetchEmergencyContacts(studentID: "4711") { result = $0 }

            waitUntil(5, shouldFail: true) { result != nil }
            XCTAssertEqual(result, expected)
            XCTAssertEqual(askCount, 2)
            // The next try opens it again
            XCTAssertEqual(isClosed, expected == .failure(.failed))
        }
    }

    // MARK: - Number of the reception

    func test_receptionPhone_whenAClassHasNoGroups_shouldStay() {
        open()
        environment.userDefaults?.receptionPhone = "+46701740699"

        // WHEN
        mock("/courses/42/sections", data: Data("[]".utf8))
        XCTAssertEqual(fetchGroups(), .success([]))
        // THEN
        XCTAssertEqual(environment.userDefaults?.receptionPhone, "+46701740699")

        // WHEN the school has taken it away
        mock("/courses/42/sections", data: Data("[{\"id\": \"13\", \"name\": \"some group\"}]".utf8))
        _ = fetchGroups()
        // THEN
        XCTAssertEqual(environment.userDefaults?.receptionPhone, nil)
    }

    func test_receptionPhone_whenTheAccountHasChanged_shouldNotBeSavedForTheNextPerson() {
        open()
        let request = request("/courses/42/sections")
        let answer = api.mock(
            request,
            data: Data("[{\"id\": \"13\", \"name\": \"some group\", \"reception_phone\": \"+46701740699\"}]".utf8)
        )
        answer.suspend()
        testee.fetchGroups { _ in }

        environment.currentSession = .make(userID: "77")
        environment.userDefaults = SessionDefaults(sessionID: "some other session")
        answer.resume()
        drainMainQueue()

        XCTAssertEqual(environment.userDefaults?.receptionPhone, nil)
    }

    // MARK: - Private helpers

    private var openAgain: Data { Data("{\"error\": \"open_again\"}".utf8) }

    private var isClosed: Bool {
        if case .closed = testee.state { true } else { false }
    }

    private var openAPI: API? {
        if case .active(let api) = testee.state { api } else { nil }
    }

    private func open() {
        testee.baseURL = .make("https://some.domain.com")
        testee.finishOpening(.success(API()))
    }

    private var tool: CourseNavigationTool {
        .init(id: testData.toolID, context_name: nil, context_id: nil, course_navigation: nil, name: nil, url: .make("https://some.domain.com:8443/launch"))
    }

    private var formRequest: URLRequest {
        var request = URLRequest(url: .make("https://some.domain.com:8443/launch"))
        request.httpMethod = "POST"
        return request
    }

    private var securityPage: Data { Data("<meta name=\"csrf-token\" content=\"some code\" />".utf8) }
    private var firstPage: URLResponse? { response(url: "https://some.domain.com:8443/sections/13") }

    private func response(url: String) -> URLResponse? {
        HTTPURLResponse(url: .make(url), statusCode: 200, httpVersion: nil, headerFields: nil)
    }

    private func kept(courseID: String = RollCallSessionTests.testData.courseID) -> RollCallSession {
        .kept(context: .course(courseID), toolID: testData.toolID, env: environment)
    }

    private func mockLaunch(action: String = "https://some.domain.com:8443/launch") {
        let page = URL.make("https://canvas.domain.com/launch-page")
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
        let form = "<form action=\"\(action)\" method=\"POST\"><input type=\"hidden\" name=\"some_field\" value=\"a&amp;b\" /></form>"
        api.mock(URLRequest(url: page), data: Data(form.utf8))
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

    private func fetchMarkedDays() -> Result<[AttendanceDay], RollCallError>? {
        var result: Result<[AttendanceDay], RollCallError>?
        testee.fetchMarkedDays(section: testData.section) { result = $0 }
        waitUntil(5, shouldFail: true) { result != nil }
        return result
    }

    private func fetchActiveDays() -> ActiveDays? {
        var result: ActiveDays?
        testee.fetchActiveDays(groupID: testData.section) { result = $0 }
        waitUntil(5, shouldFail: true) { result != nil }
        return result
    }

    /// The period of the question comes from the clock, so the clock must stand still.
    private func mockEvents(_ events: [APICalendarEvent]?) {
        Clock.mockNow(testData.date)
        api.mock(GetCalendarEventsRequest(
            contexts: [.course(testData.courseID)],
            otherContextCodes: ["course_section_\(testData.section)"],
            startDate: Clock.now.addYears(-1),
            endDate: Clock.now.addYears(1)
        ), value: events)
    }

    private func update(_ status: Status, lost: Set<AttendanceMark> = []) -> Status? {
        var result: Result<Status, RollCallError>?
        testee.updateStatus(status, lost: lost) { result = $0 }
        return try? result?.get()
    }
}
