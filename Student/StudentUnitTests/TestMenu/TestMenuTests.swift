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

final class TestMenuTests: StudentTestCase {

    private var window: UIWindow!

    override func setUp() {
        super.setUp()
        window = .init(frame: CGRect(x: 0, y: 0, width: 100, height: 200))
    }

    override func tearDown() {
        window = nil
        super.tearDown()
    }

    func test_sign_shouldBeTooLongForSwiftToHideIt() {
        XCTAssertGreaterThan(TestMenu.sign.utf8.count, 15)
    }

    // MARK: - Can open

    func test_canOpen() {
        XCTAssertEqual(TestMenu.canOpen(over: UIViewController()), true)
        XCTAssertEqual(TestMenu.canOpen(over: LoginNavigationController.create(loginDelegate: TestLoginDelegate(), app: .student)), true)
        XCTAssertEqual(TestMenu.canOpen(over: LoadingViewController.create()), false)
        XCTAssertEqual(TestMenu.canOpen(over: UINavigationController(rootViewController: LoadingViewController.create())), false)
        XCTAssertEqual(TestMenu.canOpen(over: TestMenuController(picture: nil, env: env)), false)
    }

    // MARK: - Picture

    func test_picture_whenPageHasNoLogin_shouldBeThere() {
        window.rootViewController = UINavigationController(rootViewController: UIViewController())

        XCTAssertNotNil(picture())
    }

    func test_picture_whenPageIsPrivate_shouldBeNil() {
        let page = UIViewController()
        page.view.addSubview(PrivatePageMarkView())
        window.rootViewController = UINavigationController(rootViewController: page)
        window.isHidden = false
        window.layoutIfNeeded()

        XCTAssertNil(picture())
    }

    func test_picture_whenStartOrLoginPageIsOpen_shouldBeNil() {
        // WHEN the start page is open
        let login = LoginNavigationController.create(loginDelegate: TestLoginDelegate(), app: .student)
        window.rootViewController = login
        // THEN
        XCTAssertEqual(picture(), nil)

        // WHEN the login page is open over it
        login.viewControllers.append(LoginWebViewController.create(loginDelegate: nil, method: .normalLogin))
        // THEN
        XCTAssertEqual(picture(), nil)

        // WHEN a person who is logged in has to log in again
        window.rootViewController = UINavigationController(
            rootViewController: LoginWebViewController.create(loginDelegate: nil, method: .normalLogin)
        )
        // THEN
        XCTAssertEqual(picture(), nil)
    }

    func test_picture_whenPasswordFieldIsOnTheScreen_shouldBeNil() {
        let page = UIViewController()
        let field = UITextField()
        field.isSecureTextEntry = true
        page.view.addSubview(field)
        window.rootViewController = page
        window.isHidden = false
        window.layoutIfNeeded()

        XCTAssertEqual(picture(), nil)
    }

    // MARK: - Private helpers

    /// These pages have no web view, so the answer comes at once.
    private func picture() -> UIImage? {
        var result: UIImage?
        TestMenuPicture.take(of: window) { result = $0 }
        return result
    }
}

#endif
