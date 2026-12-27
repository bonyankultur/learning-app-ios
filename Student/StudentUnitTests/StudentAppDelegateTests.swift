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
}
