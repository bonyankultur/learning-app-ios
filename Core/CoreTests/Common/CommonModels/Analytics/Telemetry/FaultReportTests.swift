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

#if TEST_MENU

@testable import Core
import TestsFoundation
import XCTest

final class FaultReportTests: CoreTestCase {

    private static let testData = (
        secret: "secret",
        name: "some name",
        course: "42",
        homeroom: "7"
    )
    private lazy var testData = Self.testData

    // MARK: - Requests

    func test_makeRequest_shouldKeepPathAndStatusButNoSecret() {
        let request = SecretRequest()
        api.mock(request, response: HTTPURLResponse(url: .make(), statusCode: 404, httpVersion: nil, headerFields: ["Set-Cookie": testData.secret]))
        let answered = expectation(description: "answered")

        api.makeRequest(request) { _, _, _ in answered.fulfill() }
        wait(for: [answered], timeout: 2)

        let line = FaultLog.shared.requests.first ?? ""
        XCTAssertEqual(line.contains(" POST /api/v1/courses/42/files/{name} 404, "), true, line)
        let report = FaultReport(page: nil, env: environment)
        XCTAssertEqual(report.message.contains(testData.secret), false)
        XCTAssertEqual(report.message.contains("Bearer"), false)
        XCTAssertEqual(report.message.contains("https"), false)
    }

    // MARK: - Facts

    func test_message_shouldNamePersonRoleAndPage() {
        environment.currentSession = .make(userName: testData.name)
        environment.app = .teacher
        let page = UIViewController()
        page.openedAddress = URL(string: "/courses/42/pages/some-page?origin=secret")

        var report = FaultReport(page: page, env: environment)
        report.text = " some text \n"

        XCTAssertEqual(report.message.hasPrefix("some text\n\nTime: "), true)
        XCTAssertEqual(report.message.contains("\nPerson: some name, teacher\n"), true)
        XCTAssertEqual(report.message.contains("\nPage: /courses/42/pages/{name}, kurs 42, class not known\n"), true)
        XCTAssertEqual(report.personName, testData.name)
        XCTAssertEqual(report.picture, nil)
    }

    func test_message_whenSideMenuIsOpen_shouldNameThePageUnderIt() {
        FaultLog.shared.addPage("/to-do")
        FaultLog.shared.addPage("/profile")
        let sideMenu = UIViewController()
        sideMenu.openedAddress = URL(string: "/profile")

        // WHEN the test menu has closed the side menu
        // THEN
        XCTAssertEqual(FaultReport(page: UIViewController(), env: environment).message.contains("\nPage: /to-do\n"), true)

        // WHEN the phone is shaken while the side menu is open
        // THEN
        XCTAssertEqual(FaultReport(page: sideMenu, env: environment).message.contains("\nPage: /to-do\n"), true)
    }

    func test_message_whenCourseHasClass_shouldNameTheNumberOfTheClass() {
        Course.make(from: .make(id: ID(testData.homeroom), course_code: "S6"))
        Course.make(from: .make(id: ID(testData.course), course_code: "S6/Reading"))
        let page = UIViewController()
        page.openedAddress = URL(string: "/courses/42")

        let report = FaultReport(page: page, env: environment)

        XCTAssertEqual(report.message.contains("Page: /courses/42, kurs 42, class 7"), true, report.message)
    }

    func test_message_whenParentIsInViewOfChild_shouldSaySo() {
        environment.currentSession = currentSession.childView(of: .make(id: "42"))

        XCTAssertEqual(FaultReport(page: nil, env: environment).message.contains(", opened by \(currentSession.userName)\n"), true)
    }
}

private struct SecretRequest: APIRequestable {
    typealias Response = APINoContent

    let method = APIMethod.post
    let path = "courses/42/files/secret-homework.pdf"
    let query: [APIQueryItem] = [.value("access_token", "secret")]
    let headers: [String: String?] = [HttpHeader.accept: "secret"]
    let body: String? = "secret"
}

#endif
