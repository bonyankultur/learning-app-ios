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
import WebKit
import XCTest

final class WebFormFocusTests: CoreTestCase {

    private var webView: WKWebView!

    override func setUp() {
        super.setUp()
        webView = .init(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        WebFormFocus.install(in: webView)
        let page = UIViewController()
        page.view.addSubview(webView)
        window.rootViewController = page
        window.isHidden = false
    }

    override func tearDown() {
        window.isHidden = true
        window.rootViewController = nil
        webView = nil
        super.tearDown()
    }

    func test_keyCommands_shouldBeTabAndShiftTabBeforeTheSystem() {
        let next = #selector(UIResponder.becomeFirstResponder)
        let previous = #selector(UIResponder.resignFirstResponder)

        let commands = WebFormFocus.keyCommands(next: next, previous: previous)

        XCTAssertEqual(commands.map(\.input), ["\t", "\t"])
        XCTAssertEqual(commands.map(\.modifierFlags), [[], .shift])
        XCTAssertEqual(commands.map(\.action), [next, previous])
        XCTAssertEqual(commands.map(\.wantsPriorityOverSystemBehavior), [true, true])
    }

    func test_move_shouldGoRoundInTheFormAndLeaveOutWhatNobodyCanUse() {
        load("""
        <a id="outside" href="#">link</a>
        <form style="display: none"><input id="hiddenForm"></form>
        <form>
            <input type="hidden" id="hiddenField"><input id="name"><input id="password" type="password">
            <button type="button" id="eye">button</button>
            <input id="disabled" disabled><input id="invisible" style="visibility: hidden"><input id="skipped" tabindex="-1">
            <a id="link" href="#">link</a><button id="send">button</button>
        </form>
        """)

        XCTAssertEqual(move(isForward: true, count: 6), "name password eye link send name")
        XCTAssertEqual(move(isForward: false, count: 5), "send link eye password name")
    }

    func test_move_whenAFieldStandsOutsideItsForm_shouldFindIt() {
        load("""
        <form id="login"><input id="name"></form><form><input id="other"></form>
        <input id="password" form="login"><button id="send" form="login">button</button>
        """)

        XCTAssertEqual(move(isForward: true, count: 4), "name password send name")
    }

    func test_move_whenThePageHasChosenAFieldWithoutKeyboard_shouldStayThere() {
        load("<form><input id=\"name\"><input id=\"password\"></form>")
        let firstPress = WebFormFocus.moveScript(isForward: true, hadKeyboard: false)

        // WHEN
        let count = run("""
        const name = document.getElementById('name')
        name.focus()
        let count = 0
        name.addEventListener('focus', () => count++)
        \(firstPress)
        return `${document.activeElement.id} ${count}`
        """)
        // THEN it has the focus anew, because only that brings the caret
        XCTAssertEqual(count, "name 1")

        // WHEN
        let focus = run("await pause(); \(WebFormFocus.moveScript(isForward: true))")
        // THEN
        XCTAssertEqual(focus, "password")
    }

    func test_move_whenTheFocusIsInAPageInsideThePage_shouldDoNothing() {
        load("<form><input id=\"name\"></form><iframe id=\"inside\" srcdoc=\"<input>\"></iframe>")

        let focus = run("document.getElementById('inside').focus(); await pause(); \(WebFormFocus.moveScript(isForward: true))")

        XCTAssertEqual(focus, "inside")
    }

    func test_move_whenThePageHasNoForm_shouldDoNothing() {
        load("<input id=\"search\"><a id=\"link\" href=\"#\">link</a>")

        XCTAssertEqual(move(isForward: true, count: 1), "")
    }

    func test_move_whenThePageMovesTheFocusToo_shouldGoOneStep() {
        load("<form><input id=\"name\"><input id=\"password\"><button id=\"send\">button</button></form>")
        let pageMove = "document.getElementById('password').focus()"

        // WHEN the page is first
        var focus = run("document.getElementById('name').focus(); await pause(); \(pageMove); \(WebFormFocus.moveScript(isForward: true))")
        // THEN
        XCTAssertEqual(focus, "password")

        // WHEN the page is second, and the app has gone back
        focus = run("await pause(); \(WebFormFocus.moveScript(isForward: false)); document.getElementById('send').focus()")
        // THEN
        XCTAssertEqual(focus, "name")
    }

    // MARK: - Private helpers

    private func load(_ body: String) {
        webView.loadHTMLString("<!doctype html><body>\(body)</body>", baseURL: nil)
        // On a slow machine the process of a web view alone can need more than eight seconds to start.
        waitUntil(30, shouldFail: true) { !webView.isLoading }
    }

    private func move(isForward: Bool, count: Int) -> String? {
        run("""
        const ids = []
        for (let step = 0; step < \(count); step++) {
            \(WebFormFocus.moveScript(isForward: isForward))
            ids.push(document.activeElement.id)
        }
        return ids.join(' ')
        """)
    }

    /// - returns: What the script returns, else the id of the element that has the focus.
    private func run(_ script: String) -> String? {
        var answer: String?
        let done = expectation(description: "Script has ended")
        webView.callAsyncJavaScript("""
        const pause = () => new Promise(done => setTimeout(done, 200))
        const answer = await (async () => { \(script) })()
        return answer ?? document.activeElement.id
        """, arguments: [:], in: nil, in: WebFormFocus.world) {
            answer = try? $0.get() as? String
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        return answer
    }
}
