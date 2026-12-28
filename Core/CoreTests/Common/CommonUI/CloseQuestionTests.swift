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
import UIKit
import XCTest

final class CloseQuestionTests: CoreTestCase {

    private var page: UIViewController!
    private var webView: DiscussionPageStub.WebView!
    private var closeCount = 0

    override func setUp() {
        super.setUp()
        page = .init()
        webView = .init()
        page.view.addSubview(webView)
        closeCount = 0
    }

    override func tearDown() {
        page = nil
        webView = nil
        super.tearDown()
    }

    func test_ask_shouldCloseOnlyWhenThePersonSaysSo() throws {
        CloseQuestion.ask(on: page, router: router) { self.closeCount += 1 }

        let question = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(question.title, "Close without saving?")
        XCTAssertEqual(question.actions.map(\.title), ["Continue Writing", "Close Without Saving"])
        XCTAssertEqual(question.actions.map(\.style), [.cancel, .destructive])
        XCTAssertEqual(closeCount, 0)

        let close = try XCTUnwrap(question.actions.last as? AlertAction)
        close.handler?(close)
        XCTAssertEqual(closeCount, 1)
    }

    func test_askIfWritten_whenNothingIsWritten_shouldCloseAtOnce() {
        webView.answer = false

        askIfWritten()

        XCTAssertEqual(router.presented, nil)
        XCTAssertEqual(closeCount, 1)
    }

    func test_askIfWritten_whenTheWebPageHasATextOrDoesNotAnswer_shouldAsk() {
        for answer in [true, nil] as [Bool?] {
            router.viewControllerCalls = []
            webView.answer = answer

            askIfWritten()

            XCTAssertEqual((router.presented as? UIAlertController)?.title, "Close without saving?")
            XCTAssertEqual(closeCount, 0)
        }
    }

    func test_askIfWritten_whenThereIsNoWebPageYet_shouldCloseAtOnce() {
        webView.removeFromSuperview()

        askIfWritten()

        XCTAssertEqual(closeCount, 1)
    }

    // MARK: - Private helpers

    private func askIfWritten() {
        CloseQuestion.askIfWritten(in: page, router: router) { self.closeCount += 1 }
    }
}
