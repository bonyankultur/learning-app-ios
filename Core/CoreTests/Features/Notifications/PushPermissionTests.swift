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
import UserNotifications
import XCTest

final class PushPermissionTests: CoreTestCase {

    private static let testData = (
        suite: "PushPermissionTests",
        firstDay: Date.make(year: 2025, month: 9, day: 15, hour: 10),
        sameDay: Date.make(year: 2025, month: 9, day: 15, hour: 20),
        nextDay: Date.make(year: 2025, month: 9, day: 16, hour: 8)
    )
    private lazy var testData = Self.testData

    private var testee: PushPermission!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: testData.suite)
        testee = PushPermission(notificationCenter: notificationCenter, defaults: defaults, retryInterval: 0.05)
        setSchool(hasPush: true)
        Clock.mockNow(testData.firstDay)
    }

    override func tearDown() {
        Clock.reset()
        UserDefaults.standard.removeObject(forKey: SchoolLogin.key)
        defaults.removePersistentDomain(forName: testData.suite)
        defaults = nil
        testee = nil
        super.tearDown()
    }

    // MARK: - Start

    func test_start_shouldRegisterCategoriesOnlyInAppWithPush() {
        // WHEN the app is not signed for push
        setSchool(hasPush: false)
        testee.start(register: {})
        // THEN
        XCTAssertEqual(notificationCenter.categories, [])

        // WHEN the app is signed for push
        setSchool(hasPush: true)
        testee.start(register: {})
        // THEN
        XCTAssertEqual(notificationCenter.categories.count, PushNotice.allCases.count)
    }

    // MARK: - Moment

    func test_shouldAsk_whenStudentHasHandedIn() {
        XCTAssertEqual(shouldAsk(at: .handIn), true)
    }

    func test_shouldAsk_whenParentIsInViewOfChild_shouldBeFalse() {
        environment.currentSession = currentSession.childView(of: .make(id: "42"))

        XCTAssertEqual(shouldAsk(at: .handIn), false)
    }

    func test_shouldAsk_whenTeacherOrParentStartsApp_shouldWaitForNextDay() {
        for app in [AppEnvironment.App.teacher, .parent] {
            defaults.removePersistentDomain(forName: testData.suite)

            Clock.mockNow(testData.firstDay)
            XCTAssertEqual(shouldAsk(at: .start(app)), false)

            Clock.mockNow(testData.sameDay)
            XCTAssertEqual(shouldAsk(at: .start(app)), false)

            Clock.mockNow(testData.nextDay)
            XCTAssertEqual(shouldAsk(at: .start(app)), true)
        }
    }

    func test_shouldAsk_whenStudentStartsApp_shouldBeFalse() {
        XCTAssertEqual(shouldAsk(at: .start(.student)), false)

        Clock.mockNow(testData.nextDay)
        XCTAssertEqual(shouldAsk(at: .start(.student)), false)
    }

    func test_shouldAsk_whenSchoolTestsPush_shouldNotWaitForNextDay() {
        setSchool(hasPush: true, isPushTest: true)

        XCTAssertEqual(shouldAsk(at: .start(.teacher)), true)
        XCTAssertEqual(shouldAsk(at: .start(.parent)), true)

        // WHEN the person has answered
        notificationCenter.authorizationStatus = .denied
        // THEN
        XCTAssertEqual(shouldAsk(at: .start(.parent)), false)
    }

    func test_ask_whenStudentStartsApp_shouldLookForAnswerOnlyInTest() {
        testee.ask(at: .start(.student))
        XCTAssertEqual(notificationCenter.authorizationStatusCallsCount, 0)

        notificationCenter.authorizationStatus = .denied
        setSchool(hasPush: true, isPushTest: true)
        testee.ask(at: .start(.student))
        XCTAssertEqual(notificationCenter.authorizationStatusCallsCount, 1)
    }

    func test_shouldAsk_whenPersonHasAnswered_shouldBeFalse() {
        for status in [UNAuthorizationStatus.denied, .authorized, .provisional] {
            notificationCenter.authorizationStatus = status
            XCTAssertEqual(shouldAsk(at: .handIn), false)
        }
    }

    func test_shouldAsk_whenAppIsNotSignedForPush_shouldBeFalseAndLeaveNoTrace() {
        setSchool(hasPush: false)

        XCTAssertEqual(shouldAsk(at: .handIn), false)
        XCTAssertEqual(shouldAsk(at: .start(.parent)), false)
        XCTAssertEqual(notificationCenter.authorizationStatusCallsCount, 0)
        XCTAssertNil(defaults.object(forKey: PushPermission.firstDayKey))
    }

    // MARK: - Our own question

    func test_show_whenPersonIsStillThere_shouldAsk() {
        let page = showPage(UIViewController())

        testee.show(.start(.teacher), to: currentSession)

        XCTAssertEqual(page.presentedViewController is UIAlertController, true)
        testee.askSystem()
        page.dismiss(animated: false)
    }

    func test_show_whenSheetIsOpen_shouldWaitAndThenAskOnThePageBelow() {
        let page = showPage(UIViewController())
        let sheet = UIViewController()
        page.present(sheet, animated: false)

        // WHEN the sheet is open, also when the question comes two times
        testee.show(.handIn, to: currentSession)
        testee.show(.handIn, to: currentSession)
        waitForTries()
        // THEN
        XCTAssertEqual(page.presentedViewController, sheet)
        XCTAssertNil(sheet.presentedViewController)

        // WHEN the sheet is closed
        page.dismiss(animated: false)
        waitUntil(5) { page.presentedViewController is UIAlertController }
        // THEN
        XCTAssertEqual(page.presentedViewController is UIAlertController, true)

        // WHEN the person has pressed the button
        testee.askSystem()
        // UIKit does not close a message that is still coming.
        waitUntil(5) { page.presentedViewController?.isBeingPresented == false }
        page.dismiss(animated: false)
        waitUntil(5) { page.presentedViewController == nil }
        waitForTries()
        // THEN
        XCTAssertNil(page.presentedViewController)
    }

    func test_show_whenAnotherPageClosesTheQuestion_shouldAskAgain() {
        let page = showPage(UIViewController())
        testee.show(.handIn, to: currentSession)
        // UIKit does not close a message that is still coming.
        waitUntil(5) { page.presentedViewController?.isBeingPresented == false }
        let question = page.presentedViewController
        XCTAssertEqual(question is UIAlertController, true)

        page.dismiss(animated: false)
        waitUntil(5) { page.presentedViewController is UIAlertController && page.presentedViewController !== question }

        XCTAssertEqual(page.presentedViewController is UIAlertController, true)
        XCTAssertNotEqual(page.presentedViewController, question)
        testee.askSystem()
        page.dismiss(animated: false)
    }

    func test_show_whenPageRefusesTheQuestion_shouldTryAgain() {
        let page = RefusingPage()
        showPage(page)

        testee.show(.handIn, to: currentSession)
        XCTAssertNil(page.presentedViewController)

        page.isRefusing = false
        waitUntil(5) { page.presentedViewController is UIAlertController }
        XCTAssertEqual(page.presentedViewController is UIAlertController, true)
        testee.askSystem()
        page.dismiss(animated: false)
    }

    func test_show_whenPersonLogsOutWhileSheetIsOpen_shouldGiveUp() {
        let page = showPage(UIViewController())
        page.present(UIViewController(), animated: false)
        testee.show(.handIn, to: currentSession)

        environment.currentSession = nil
        page.dismiss(animated: false)
        waitUntil(5) { page.presentedViewController == nil }
        waitForTries()

        XCTAssertNil(page.presentedViewController)
    }

    func test_show_whenPersonAnswersWhileSheetIsOpen_shouldNotAskAgain() {
        let page = showPage(UIViewController())
        page.present(UIViewController(), animated: false)
        testee.show(.handIn, to: currentSession)

        notificationCenter.authorizationStatus = .authorized
        page.dismiss(animated: false)
        waitUntil(5) { page.presentedViewController == nil }
        waitForTries()

        XCTAssertNil(page.presentedViewController)
    }

    func test_show_whenPersonHasLoggedOut_shouldGiveUpWithoutTrace() {
        let page = showPage(UIViewController())

        // WHEN nobody is logged in
        environment.currentSession = nil
        testee.show(.start(.teacher), to: currentSession)
        // THEN
        XCTAssertNil(page.presentedViewController)

        // WHEN another person is logged in
        environment.currentSession = .make(userID: "42")
        testee.show(.start(.teacher), to: currentSession)
        // THEN
        XCTAssertNil(page.presentedViewController)

        // iOS was not asked, so the question can come at the next moment.
        XCTAssertNil(notificationCenter.authorizationRequestOptions)
    }

    func test_show_whenLoginPageIsOpen_shouldGiveUp() {
        let page = showPage(LoginNavigationController.create(loginDelegate: login, app: .student))

        testee.show(.start(.teacher), to: currentSession)

        XCTAssertNil(page.presentedViewController)
    }

    // MARK: - System question

    func test_askSystem_shouldRegisterPhoneOnlyAfterYes() {
        let noRegistration = expectation(description: "not registered")
        noRegistration.isInverted = true
        testee.start { noRegistration.fulfill() }

        // WHEN the person says no
        notificationCenter.authorized = false
        testee.askSystem()
        // THEN
        XCTAssertEqual(notificationCenter.authorizationRequestOptions, [.badge, .sound, .alert])
        wait(for: [noRegistration], timeout: 0.1)

        // WHEN the person says yes
        let registration = expectation(description: "registered")
        testee = PushPermission(notificationCenter: notificationCenter, defaults: defaults)
        testee.start { registration.fulfill() }
        notificationCenter.authorized = true
        testee.askSystem()
        // THEN
        wait(for: [registration], timeout: 1)
    }

    // MARK: - Private helpers

    /// Longer than some tries of `testee`. A busy Mac can need much more time than the tries.
    private func waitForTries() {
        let tries = expectation(description: "some tries")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { tries.fulfill() }
        wait(for: [tries], timeout: 10)
    }

    /// iOS does this without an error, for example while another page comes or goes.
    private final class RefusingPage: UIViewController {
        var isRefusing = true

        override func present(_ page: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
            guard !isRefusing else { return }
            super.present(page, animated: animated, completion: completion)
        }
    }

    @discardableResult
    private func showPage(_ page: UIViewController) -> UIViewController {
        window.rootViewController = page
        window.layoutIfNeeded()
        return page
    }

    private func shouldAsk(at moment: PushPermission.Moment) -> Bool? {
        var result: Bool?
        testee.shouldAsk(at: moment) { result = $0 }
        return result
    }

    private func setSchool(hasPush: Bool, isPushTest: Bool = false) {
        UserDefaults.standard.set(
            ["host": "some.domain.com", "clientID": "some id", "clientSecret": "some secret", "push": hasPush, "pushTest": isPushTest],
            forKey: SchoolLogin.key
        )
    }
}
