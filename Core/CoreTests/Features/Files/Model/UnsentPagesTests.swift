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
import XCTest

final class UnsentPagesTests: CoreTestCase {

    private final class Page: UIViewController, KeepsUnsentWork {
        var keepsUnsentWork = true
        var closeCount = 0

        func willCloseForAnotherUser() { closeCount += 1 }
    }

    private var root: UIViewController!

    override func setUp() {
        super.setUp()
        UnsentRecording.forgetAll()
        root = UIViewController()
        window.rootViewController = root
    }

    override func tearDown() {
        root = nil
        super.tearDown()
    }

    func test_loss_shouldBeUnknownForAPageThatDoesNotKeepItsWork() {
        // WHEN there is no page on top
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)

        // WHEN the page keeps the work
        let page = Page()
        root.present(UINavigationController(rootViewController: page), animated: false)
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)

        // WHEN something is not saved yet
        page.keepsUnsentWork = false
        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)
    }

    func test_loss_whenAnotherPageIsOnTop_shouldLookAtBoth() {
        let page = Page()
        root.present(page, animated: false)
        // UIKit drops a second page that comes before the first one is there.
        waitUntil(5, shouldFail: true) { page.viewIfLoaded?.window != nil && !page.isBeingPresented }
        page.present(UIViewController(), animated: false)
        waitUntil(5, shouldFail: true) { page.presentedViewController != nil }

        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)
    }

    func test_loss_whenARecordingIsNotSent_shouldNameItOnlyIfNothingElseIsLost() {
        let page = Page()
        let recorder = UIViewController()
        root.present(page, animated: false)
        page.present(recorder, animated: false)
        var recording: UnsentRecording? = .init(page: recorder) {}
        XCTAssertNotNil(recording)

        // WHEN the page under the recorder keeps its work
        XCTAssertEqual(UnsentPages.loss(env: environment), .recording)

        // WHEN it does not
        page.keepsUnsentWork = false
        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)

        // WHEN the recorder is a part of the first page
        root.dismiss(animated: false)
        waitUntil(5, shouldFail: true) { root.presentedViewController == nil }
        XCTAssertEqual(UnsentPages.loss(env: environment), .recording)

        // WHEN it is sent
        recording = nil
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)
    }

    func test_willCloseForAnotherUser_shouldStopTheRecordingAndTellThePages() {
        let page = Page()
        root.present(UINavigationController(rootViewController: page), animated: false)
        var stopCount = 0
        let recording = UnsentRecording(page: nil) { stopCount += 1 }

        withExtendedLifetime(recording) {
            UnsentPages.willCloseForAnotherUser(env: environment)
        }

        XCTAssertEqual(stopCount, 1)
        XCTAssertEqual(page.closeCount, 1)
    }

    // MARK: - Message

    func test_messagePage_shouldKeepItsWork() throws {
        let page = ComposeMessageAssembly.makeComposeMessageViewController(env: environment)

        let testee = try XCTUnwrap(page as? KeepsUnsentWork)

        XCTAssertEqual(testee.keepsUnsentWork, true)
    }
}
