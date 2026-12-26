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
@testable import Student
import TestsFoundation
import XCTest

final class ChangePersonViewModelTests: StudentTestCase {

    private final class Delegate: LoginDelegate {
        enum Call: Equatable {
            case changeUser
            case login(LoginSession)
            case leaveChildView(LoginSession)
            case logout(LoginSession)
        }
        var calls: [Call] = []

        func openExternalURL(_ url: URL) {}
        func changeUser() { calls.append(.changeUser) }
        func userDidLogin(session: LoginSession) { calls.append(.login(session)) }
        func userDidStopActing(as session: LoginSession) { calls.append(.leaveChildView(session)) }
        func userDidLogout(session: LoginSession) { calls.append(.logout(session)) }
    }

    private static let testData = (
        now: Date.make(year: 2025, month: 9, day: 25),
        parent: LoginSession.make(lastUsedAt: .make(year: 2025, month: 9, day: 20), userID: "7"),
        teacher: LoginSession.make(lastUsedAt: .make(year: 2025, month: 9, day: 15), userID: "42")
    )
    private lazy var testData = Self.testData

    private var childView: LoginSession!
    private var delegate: Delegate!
    private var window: UIWindow!

    override func setUp() {
        super.setUp()
        childView = testData.parent.childView(of: .make(id: "100"))
        delegate = .init()
        window = .init()
        window.rootViewController = UIViewController()
        env.loginDelegate = delegate
        env.window = window
        env.currentSession = testData.parent
        LoginSession.sessions = [testData.teacher, testData.parent, childView]
        Clock.mockNow(testData.now)
        // The recorder of another test can still be there.
        UnsentRecording.forgetAll()
    }

    override func tearDown() {
        LoginSession.clearAll()
        Clock.reset()
        childView = nil
        delegate = nil
        window = nil
        super.tearDown()
    }

    // MARK: - Persons

    func test_persons_shouldHaveSavedLoginsWithoutChildViews() {
        XCTAssertEqual(ChangePersonViewModel(env: env).persons, [
            .init(session: testData.parent, isOpen: true),
            .init(session: testData.teacher, isOpen: false)
        ])
    }

    func test_persons_whenChildViewOrNobodyIsOpen_shouldHaveNoOpenOne() {
        // WHEN
        env.currentSession = childView
        // THEN
        XCTAssertEqual(ChangePersonViewModel(env: env).persons.map(\.isOpen), [false, false])

        // WHEN
        env.currentSession = nil
        // THEN
        XCTAssertEqual(ChangePersonViewModel(env: env).persons.map(\.isOpen), [false, false])
    }

    // MARK: - Open

    func test_open_whenAnotherPerson_shouldChangeUserAndKeepTheLogins() {
        let testee = ChangePersonViewModel(env: env)

        testee.open(testee.persons[1])

        XCTAssertEqual(delegate.calls, [.changeUser, .login(testData.teacher)])
        guard case .login(let session) = delegate.calls.last else { return XCTFail("no login") }
        XCTAssertEqual(session.lastUsedAt, testData.now)
        XCTAssertEqual(window.rootViewController is LoadingViewController, true)
    }

    func test_open_whenPersonIsOpen_shouldDoNothing() {
        let testee = ChangePersonViewModel(env: env)

        testee.open(testee.persons[0])

        XCTAssertEqual(delegate.calls, [])
    }

    func test_open_whenChildViewIsOpen() {
        env.currentSession = childView
        let testee = ChangePersonViewModel(env: env)

        // WHEN the parent of the child comes back
        testee.open(testee.persons[0])
        // THEN
        XCTAssertEqual(delegate.calls, [.leaveChildView(childView), .login(testData.parent)])

        // WHEN another person comes
        delegate.calls = []
        testee.open(testee.persons[1])
        // THEN
        XCTAssertEqual(delegate.calls, [.changeUser, .login(testData.teacher)])
    }

    func test_open_whenPhoneHasNoNetwork_shouldStay() {
        OfflineModeAssembly.mock(OfflineModeInteractorMock(mockIsInOfflineMode: true))
        let testee = ChangePersonViewModel(env: env)

        testee.open(testee.persons[1])
        testee.logInWithAnotherAccount()

        XCTAssertEqual(delegate.calls, [])
    }

    // MARK: - Question

    func test_open_whenSomethingIsNotSent_shouldAskAsTheSideMenuDoes() throws {
        let recording = UnsentRecording(page: nil) {}
        try withExtendedLifetime(recording) {
            let testee = ChangePersonViewModel(env: env)

            // WHEN
            testee.open(testee.persons[1])
            // THEN
            let question = try XCTUnwrap(router.presented as? UIAlertController)
            XCTAssertEqual(question.message, "The recording is not saved. Do you want to change user anyway?")
            XCTAssertEqual(question.actions.map(\.title), ["Cancel", "Change Anyway"])
            XCTAssertEqual(delegate.calls, [])

            // WHEN
            let change = try XCTUnwrap(question.actions.last as? AlertAction)
            change.handler?(change)
            // THEN
            XCTAssertEqual(delegate.calls, [.changeUser, .login(testData.teacher)])
        }
    }

    func test_logInWithAnotherAccount_whenAPageHoldsSomething_shouldKeepItOpenUntilTheAnswer() throws {
        let scene = UIWindow.inTestScene()
        scene.rootViewController = UIViewController()
        scene.isHidden = false
        env.window = scene
        let page = UIViewController()
        scene.rootViewController?.present(page, animated: false)
        waitUntil(5, shouldFail: true) { page.viewIfLoaded?.window != nil && !page.isBeingPresented }
        page.present(TestMenuController(picture: nil, env: env), animated: false)
        waitUntil(5, shouldFail: true) { page.presentedViewController?.viewIfLoaded?.window != nil && page.presentedViewController?.isBeingPresented == false }

        ChangePersonViewModel(env: env).logInWithAnotherAccount()

        waitUntil(5, shouldFail: true) { router.presented is UIAlertController }
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "Anything that you have not sent or saved is lost.")
        XCTAssertNil(page.presentedViewController)
        XCTAssertNotNil(page.presentingViewController)
        XCTAssertEqual(delegate.calls, [])
        scene.rootViewController?.dismiss(animated: false)
        scene.isHidden = true
    }

    // MARK: - Another account

    func test_logInWithAnotherAccount_shouldLogOutNobody() {
        ChangePersonViewModel(env: env).logInWithAnotherAccount()

        XCTAssertEqual(delegate.calls, [.changeUser])
    }
}

#endif
