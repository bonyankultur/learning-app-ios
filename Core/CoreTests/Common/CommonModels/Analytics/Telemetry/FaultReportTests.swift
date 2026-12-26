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

    func test_message_whenTabIsOpen_shouldNameTheTabAndThePageInIt() {
        let todo = UINavigationController(rootViewController: UIViewController())
        let tabs = UITabBarController()
        tabs.viewControllers = [
            makeTab(UIViewController(), id: "dashboardTab", title: "name 1"),
            makeTab(todo, id: "todoTab", title: "name 2"),
            makeTab(UIViewController(), id: "alertsTab", title: "name 3")
        ]
        let window = UIWindow.inTestScene(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.rootViewController = tabs
        window.isHidden = false
        window.layoutIfNeeded()

        // WHEN the first page of a tab is open
        // THEN
        XCTAssertEqual(pageLine(of: tabs), "Page: name 1 (/)")

        // WHEN the tab changes
        tabs.selectedIndex = 2
        waitUntil(shouldFail: true) { tabs.selectedViewController?.viewIfLoaded?.window != nil }
        // THEN
        XCTAssertEqual(pageLine(of: tabs), "Page: name 3 (/alerts)")

        tabs.selectedIndex = 1
        waitUntil(shouldFail: true) { todo.viewIfLoaded?.window != nil }
        // THEN
        XCTAssertEqual(pageLine(of: tabs), "Page: name 2 (/to-do)")

        // WHEN a task is open in the tab
        let task = UIViewController()
        task.openedAddress = URL(string: "/api/v1/courses/42/assignments/7")
        todo.setViewControllers([UIViewController(), task], animated: false)
        waitUntil(shouldFail: true) { task.viewIfLoaded?.window != nil }
        // THEN
        XCTAssertEqual(pageLine(of: tabs), "Page: /courses/42/assignments/7, kurs 42, class not known")

        window.isHidden = true
    }

    // MARK: - Change of the person

    func test_lists_whenPersonChanges_shouldBeEmpty() {
        let env = AppEnvironment()
        let parent = LoginSession.make(userID: "42")
        let changes: [(String, () -> Void)] = [
            ("login", { env.currentSession = parent }),
            ("opening of a child's view", { env.currentSession = parent.childView(of: .make(id: "7")) }),
            ("closing of a child's view", { env.currentSession = parent }),
            ("other person", { env.currentSession = .make(userID: "100") }),
            ("logout", { env.currentSession = nil })
        ]

        FaultLog.shared.clear()

        for (name, change) in changes {
            // WHEN
            let sentAt = Date()
            addRequest(sentAt: sentAt)
            FaultLog.shared.addPage("/to-do", tabName: testData.name)
            XCTAssertEqual(FaultLog.shared.requests.count, 1, name)
            change()
            // THEN
            XCTAssertEqual(FaultLog.shared.requests, [], name)
            XCTAssertEqual(FaultLog.shared.pages, [], name)

            // WHEN an answer for the former person comes after the change
            addRequest(sentAt: sentAt)
            // THEN
            XCTAssertEqual(FaultLog.shared.requests, [], name)
        }
    }

    func test_lists_whenSamePersonGetsNewToken_shouldStay() {
        let env = AppEnvironment()
        env.currentSession = .make(accessToken: "some token", userID: "42")
        FaultLog.shared.addPage("/to-do")

        env.currentSession = .make(accessToken: "new token", userID: "42")

        XCTAssertEqual(FaultLog.shared.pages.count, 1)
    }

    // MARK: - Class and child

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

    // MARK: - Private helpers

    private func makeTab(_ page: UIViewController, id: String, title: String) -> UIViewController {
        page.tabBarItem = UITabBarItem(title: title, image: nil, selectedImage: nil)
        page.tabBarItem.accessibilityIdentifier = "TabBar.\(id)"
        return page
    }

    private func pageLine(of page: UIViewController) -> String? {
        FaultReport(page: page, env: environment).facts.first { $0.hasPrefix("Page: ") }
    }

    private func addRequest(sentAt: Date) {
        let url = URL.make("https://school.test/api/v1/courses/42")
        FaultLog.shared.add(URLRequest(url: url), ownServer: url, sentAt: sentAt, response: nil, error: nil)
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
