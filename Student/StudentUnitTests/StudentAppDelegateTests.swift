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
@testable import Student
import TestsFoundation
import XCTest

final class StudentAppDelegateTests: StudentTestCase {

    private static let link = URL(string: "https://school.example.com/courses/1")!

    private var testee: StudentAppDelegate!

    override func setUp() {
        super.setUp()
        testee = .init()
        XCTAssertEqual(testee.environment === env, true)
    }

    override func tearDown() {
        LoginSession.startsWithStartPage = false
        testee = nil
        super.tearDown()
    }

    // MARK: - No class yet

    func test_showView_whenOnlyTeachersHaveALogin_shouldGiveNobodyElseAView() {
        useSchool(["pupils": false])

        for role in [AppRole.student, .parent] {
            testee.window?.rootViewController = nil

            testee.showView(for: role, experience: .academic, of: currentSession)

            XCTAssertEqual(testee.window?.rootViewController is WrongAppViewController, true, role.rawValue)
            XCTAssertEqual(testee.hasNoView, true, role.rawValue)
        }
    }

    func test_noClassYet_shouldOpenNoLinkAndForgetTheOneThatHasWaited() {
        useSchool(["pupils": false])
        env.router = TestRouter()
        var opened: [String] = []
        env.performAfterStartup { opened.append("waited") }

        testee.showView(for: .student, experience: .academic, of: currentSession)

        XCTAssertEqual(testee.openURL(Self.link), false)
        XCTAssertEqual(router.calls.count, 0)
        env.startupDidComplete()
        XCTAssertEqual(opened, [])
    }

    func test_askAgainForAClass_shouldOpenTheViewWhenTheSchoolHasAddedTheTeacher() {
        useSchool(["pupils": false])
        testee.showView(for: .student, experience: .academic, of: currentSession)

        // WHEN there is no answer
        api.mock(GetOwnEnrollmentTypesRequest(), error: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))
        testee.askAgainForAClass()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.hasNoView, true)

        // WHEN the teacher has no class yet
        api.mock(GetOwnEnrollmentTypesRequest(), value: [])
        testee.askAgainForAClass()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.hasNoView, true)

        // WHEN
        api.mock(GetOwnEnrollmentTypesRequest(), value: [.init(type: "TeacherEnrollment")])
        testee.askAgainForAClass()
        // THEN
        waitUntil(5, shouldFail: true) { testee.hasNoView == false }
        XCTAssertEqual(testee.window?.rootViewController is UITabBarController, true)
        XCTAssertEqual(env.app, .teacher)
    }

    func test_applicationWillEnterForeground_shouldAskAgainForAClass() {
        useSchool(["pupils": false])
        testee.showView(for: .student, experience: .academic, of: currentSession)
        XCTAssertEqual(testee.hasNoView, true)
        api.mock(GetOwnEnrollmentTypesRequest(), value: [.init(type: "TeacherEnrollment")])

        testee.applicationWillEnterForeground(.shared)

        waitUntil(5, shouldFail: true) { testee.hasNoView == false }
    }

    func test_askAgainForAClass_whenAQuestionIsOpen_shouldCloseItBeforeTheViewChanges() throws {
        useSchool(["pupils": false])
        let window = UIWindow.inTestScene()
        testee.window = window
        window.makeKeyAndVisible()
        testee.showView(for: .student, experience: .academic, of: currentSession)
        let page = try XCTUnwrap(window.rootViewController)
        page.present(UIAlertController(title: "some question", message: nil, preferredStyle: .alert), animated: false)
        waitUntil(5, shouldFail: true) { page.presentedViewController != nil }
        api.mock(GetOwnEnrollmentTypesRequest(), value: [.init(type: "TeacherEnrollment")])

        testee.askAgainForAClass()

        waitUntil(5, shouldFail: true) { testee.hasNoView == false }
        waitUntil(5, shouldFail: true) { page.presentedViewController == nil }
        window.isHidden = true
    }

    func test_askAgainForAClass_whenAnotherPersonIsThereSince_shouldLeaveTheirQuestionOpen() throws {
        useSchool(["pupils": false])
        let window = UIWindow.inTestScene()
        testee.window = window
        window.makeKeyAndVisible()
        testee.showView(for: .student, experience: .academic, of: currentSession)
        let page = try XCTUnwrap(window.rootViewController)
        let answer = api.mock(GetOwnEnrollmentTypesRequest(), value: [.init(type: "TeacherEnrollment")])
        answer.suspend()
        testee.askAgainForAClass()
        waitUntil(5, shouldFail: true) { answer.queue.count == 1 }

        // WHEN
        env.currentSession = .make(userID: "some other id")
        page.present(UIAlertController(title: "some question", message: nil, preferredStyle: .alert), animated: false)
        waitUntil(5, shouldFail: true) { page.presentedViewController != nil }
        answer.resume()
        drainMainQueue()

        // THEN
        XCTAssertEqual(testee.hasNoView, true)
        XCTAssertNotNil(page.presentedViewController)
        window.isHidden = true
    }

    func test_showView_whenAPersonHasNoView_shouldSendNothingOfTheirs() throws {
        useSchool(["pupils": false])
        let file: File = databaseClient.insert()
        file.filename = "name.txt"
        file.batchID = "assignment-2"
        file.localFileURL = UnsentWorkFolder.shared.uploads.appendingPathComponent("StudentAppDelegateTests/name.txt")
        file.id = "5"
        file.setUser(session: currentSession)
        file.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
        try databaseClient.save()
        UnsentWorkFolder.shared.setStoppedByLogin(true, for: file)
        addTeardownBlock { UnsentWorkFolder.shared.setStoppedByLogin(false, for: file) }
        var questions = 0
        api.mock(GetAssignmentRequest(courseID: "1", assignmentID: "2", include: [.submission])) { _ in
            questions += 1
            return (nil, nil, NSError.internalError())
        }

        // WHEN the person has no view
        testee.showView(for: .student, experience: .academic, of: currentSession)
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.hasNoView, true)
        XCTAssertEqual(questions, 0)

        // WHEN the work is sent, to see that the test would hear it
        StoppedWorkSender(env: env).send()
        // THEN
        waitUntil(5, shouldFail: true) { questions == 1 }
    }

    // MARK: - Files that a person has opened

    func test_openedFiles_whenThePersonLeaves_shouldGo() throws {
        let window = UIWindow.inTestScene()
        window.rootViewController = UIViewController()
        testee.window = window
        env.window = window
        let session: LoginSession = currentSession

        // WHEN another person comes, and the login stays
        LoginSession.add(session)
        WebStore.open(for: session)
        var file = try saveOpenedFile(of: session)
        testee.changeUser()
        // THEN
        XCTAssertEqual(WebStore.current.isPersistent, false)
        XCTAssertEqual(FileManager.default.fileExists(atPath: file.path), false)

        // WHEN the person logs out
        env.currentSession = session
        file = try saveOpenedFile(of: session)
        testee.userDidLogout(session: session)
        // THEN
        XCTAssertEqual(FileManager.default.fileExists(atPath: file.path), false)
    }

    private func saveOpenedFile(of session: LoginSession) throws -> URL {
        let file = URL.Directories.temporary.appendingPathComponent("\(session.uniqueID)/7/some_name.txt")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("some text".utf8).write(to: file)
        return file
    }

    // MARK: - Links from outside, and pushes

    func test_openURL_whenItIsATab_shouldOpenIt() {
        let tabs = showTabs()

        for (link, tab) in [("/calendar", 1), ("/", 0), ("/conversations", 4), ("canvas-courses://some.domain.com", 0)] {
            XCTAssertEqual(testee.openURL(.make(link)), true, link)
            XCTAssertEqual(tabs.selectedIndex, tab, link)
        }
        XCTAssertNil(tabs.presentedViewController)
        testee.window?.isHidden = true
    }

    func test_openURL_whenItIsATabAndSomethingIsNotSent_shouldAskFirst() throws {
        let tabs = showTabs()
        let page = UIViewController()
        tabs.present(page, animated: false)
        waitUntil(5, shouldFail: true) { page.viewIfLoaded?.window != nil && !page.isBeingPresented }

        // WHEN
        XCTAssertEqual(testee.openURL(.make("/calendar"), userInfo: ["forceRefresh": true]), true)
        // THEN
        waitUntil(5, shouldFail: true) { page.presentedViewController is UIAlertController }
        XCTAssertEqual(tabs.selectedIndex, 0)
        XCTAssertEqual(tabs.presentedViewController, page)

        // WHEN
        let alert = try XCTUnwrap(page.presentedViewController as? UIAlertController)
        (alert.actions.last as? AlertAction)?.handler?(AlertAction())
        // THEN
        waitUntil(5, shouldFail: true) { tabs.selectedIndex == 1 }
        XCTAssertNil(tabs.presentedViewController)
        testee.window?.isHidden = true
    }

    func test_openURL_whenItIsNoTab_shouldOpenItAboveWhatIsNotSent() {
        for link in ["/calendar?event_id=42", "/conversations/42"] {
            let tabs = showTabs()
            let page = UIViewController()
            tabs.present(page, animated: false)
            waitUntil(5, shouldFail: true) { page.viewIfLoaded?.window != nil && !page.isBeingPresented }

            XCTAssertEqual(testee.openURL(.make(link)), true, link)

            waitUntil(5, shouldFail: true) { page.presentedViewController is UINavigationController }
            XCTAssertEqual(tabs.presentedViewController, page, link)
            XCTAssertEqual(tabs.selectedIndex, 0, link)
            testee.window?.isHidden = true
        }
    }

    // MARK: - Late answer

    func test_showView_whenAnotherAccountIsOpenSince_shouldLeaveItsPage() {
        let page = UIViewController()
        testee.window?.rootViewController = page
        let session: LoginSession = currentSession

        // WHEN
        env.currentSession = .make(userID: "some other id")
        testee.showView(for: .teacher, experience: .academic, of: session)
        // THEN
        XCTAssertEqual(testee.window?.rootViewController, page)
        XCTAssertEqual(env.app, .student)

        // WHEN the person has gone back to the start page
        env.currentSession = session
        LoginSession.startsWithStartPage = true
        testee.showView(for: .teacher, experience: .academic, of: session)
        // THEN
        XCTAssertEqual(testee.window?.rootViewController, page)
        XCTAssertEqual(env.app, .student)
    }

    // MARK: - Private helpers

    private func showTabs() -> StudentTabBarController {
        let tabs = StudentTabBarController(isLearnerDashboardEnabledOnInstance: false)
        let window = UIWindow.inTestScene()
        window.rootViewController = tabs
        window.makeKeyAndVisible()
        testee.window = window
        env.window = window
        // Without a saved login, a link opens the login page.
        LoginSession.add(currentSession)
        env.startupDidComplete()
        return tabs
    }
}
