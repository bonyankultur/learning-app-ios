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
import WebKit
import XCTest

final class CoreWebViewUnsentTextTests: CoreTestCase {

    private final class SilentWebView: CoreWebView {
        override func evaluateJavaScript(_ javaScriptString: String, completionHandler: (@MainActor (Any?, (any Error)?) -> Void)? = nil) {}
    }

    private var testee: CoreWebView!

    override func setUp() {
        super.setUp()
        testee = CoreWebView()
        window.rootViewController?.view.addSubview(testee)
        testee.frame = CGRect(x: 0, y: 0, width: 300, height: 600)
    }

    override func tearDown() {
        testee.removeFromSuperview()
        testee = nil
        super.tearDown()
    }

    func test_unsentText_whenThePersonOnlyReads_shouldBeFalse() {
        XCTAssertEqual(answer(after: """
            document.body.innerHTML = '<p>some text</p><input type="text" value="some search"><textarea></textarea>'
                + '<textarea style="display: none">old text</textarea>'
            addFrame('<p>some text</p><img>', false)
        """), false)
    }

    func test_unsentText_inTheEditor() {
        // WHEN the person has opened it, and has written nothing
        XCTAssertEqual(answer(after: "addFrame('<p><br></p>', true)"), false)
        // WHEN there is a text
        XCTAssertEqual(answer(after: "addFrame('<p>some text</p>', true)"), true)
        // WHEN there is only a picture
        XCTAssertEqual(answer(after: "addFrame('<p><img></p>', true)"), true)
        // WHEN it is no frame
        XCTAssertEqual(answer(after: "document.body.innerHTML = '<div contenteditable=\"true\">some text</div>'"), true)
    }

    func test_unsentText_whenAnOldAnswerIsOpen_shouldBeTrueOnlyAfterAChange() {
        let open = """
            const body = addFrame('<p>old text</p>', true)
            window.tinymce = { get: () => [{ getBody: () => body, startContent: '<p>old text</p>', getContent: () => body.innerHTML }] }
        """
        XCTAssertEqual(answer(after: open), false)
        XCTAssertEqual(answer(after: open + "; body.innerHTML = '<p>new text</p>'"), true)
    }

    func test_unsentText_inALargeField() {
        XCTAssertEqual(answer(after: "document.body.innerHTML = '<textarea>some text</textarea>'"), true)
    }

    func test_unsentText_whenThereIsOnlyAFile() {
        // WHEN the form is open and empty
        XCTAssertEqual(answer(after: form(attachment: "<button data-testid=\"attach-btn\">some title</button>")), false)
        // WHEN a file is on its way
        XCTAssertEqual(answer(after: form(attachment: "", isSendOff: true)), true)
        // WHEN it is attached
        let file = "<span data-testid=\"removable-item\">some file</span>"
        XCTAssertEqual(answer(after: form(attachment: file)), true)
        // WHEN the form is closed, or the file belongs to an answer that is sent
        XCTAssertEqual(answer(after: form(attachment: file, isHidden: true)), false)
        XCTAssertEqual(answer(after: "document.body.innerHTML = '\(file)'"), false)
    }

    func test_unsentText_inAFieldWithOneLine_shouldBeTrueOnlyAfterAChange() {
        loadForm()
        let open = """
            document.body.innerHTML = '<input id="title" value="old title">'
            const title = document.getElementById('title')
            title.dispatchEvent(new FocusEvent('focusin', { bubbles: true }))
        """

        XCTAssertEqual(answer(after: open), false)
        XCTAssertEqual(answer(after: open + "; title.value = 'new title'"), true)
        XCTAssertEqual(answer(after: open + "; title.value = 'new title'; title.value = 'old title'"), false)
    }

    func test_unsentText_inAForm_whenAFileComesOrGoes_shouldBeTrue() {
        let file = "<i data-testid=\"removable-item\">some file</i>"
        let attach = "<button data-testid=\"attach-btn\">some title</button>"
        let touch = "document.body.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true }))"

        // WHEN there is an old file, and the person only looks
        loadForm()
        XCTAssertEqual(answer(after: "document.body.innerHTML = '\(file)'; \(touch)"), false)
        // WHEN the person takes it away
        XCTAssertEqual(answer(after: "document.body.innerHTML = ''"), true)

        // WHEN the person attaches the first one
        loadForm()
        let start = "document.body.innerHTML = '\(attach)'; \(touch)"
        XCTAssertEqual(answer(after: start), false)
        XCTAssertEqual(answer(after: start + "; document.body.innerHTML = '\(file)'"), true)
        // WHEN it is still on its way
        XCTAssertEqual(answer(after: start + "; document.body.innerHTML = ''"), true)
    }

    func test_unsentText_inAForm_whenCanvasGivesTheEditorAnOldText_shouldBeTrueOnlyAfterAChange() {
        // WHEN nobody has touched it
        loadForm()
        XCTAssertEqual(answer(after: openEditor), false)
        // WHEN the person only comes and goes: the editor calls that a change
        XCTAssertEqual(answer(after: "\(touchEditor); window.editor.isChanged = true", isSamePage: true), false)
        // WHEN the person makes a word bold
        XCTAssertEqual(answer(after: "window.editor.getBody().innerHTML = '<p><b>old</b> text</p>'", isSamePage: true), true)
        // WHEN the editor calls itself not changed again, for example after a save of its own
        XCTAssertEqual(answer(after: "window.editor.isChanged = false", isSamePage: true), true)
        waitForTheScript()
        XCTAssertEqual(answer(after: touchEditor, isSamePage: true), true)
        // WHEN the editor is away, or Canvas has built it again with the new text
        XCTAssertEqual(answer(after: "delete window.tinymce", isSamePage: true), true)
        XCTAssertEqual(answer(after: "\(openEditor); body.innerHTML = '<p><b>old</b> text</p>'; \(touchEditor)"), true)
    }

    func test_unsentText_inAForm_whenTheEditorDoesNotSeeTheWriting_shouldBeTrue() {
        loadForm()
        XCTAssertEqual(answer(after: openEditor), false)
        XCTAssertEqual(answer(after: "window.editor.getBody().dispatchEvent(new InputEvent('input'))", isSamePage: true), true)
        // WHEN Canvas has built the editor again
        XCTAssertEqual(answer(after: openEditor), true)
    }

    func test_unsentText_inAForm_whenTheTextIsShownAsHTML_shouldBeTrueOnlyAfterAChange() {
        let open = "document.body.innerHTML = '<div class=\"cm-content\" contenteditable=\"true\">old text</div>'"

        loadForm()
        XCTAssertEqual(answer(after: open), false)
        XCTAssertEqual(
            answer(after: open + "; document.body.firstChild.dispatchEvent(new InputEvent('input', { bubbles: true }))"),
            true
        )
        // WHEN the person is back in the editor, which has heard nothing of it
        XCTAssertEqual(answer(after: ""), true)
    }

    func test_unsentText_inAFieldForASearch_shouldBeFalse() {
        loadForm(at: "https://school.test/courses/1/discussion_topics/7")

        XCTAssertEqual(answer(after: """
            document.body.innerHTML = '<input id="search">'
            const field = document.getElementById('search')
            field.dispatchEvent(new FocusEvent('focusin', { bubbles: true }))
            field.value = 'some search'
        """), false)
    }

    func test_unsentText_whenThePageDoesNotAnswer_shouldGiveNilOnce() {
        var answers: [Bool?] = []

        SilentWebView().askForUnsentText(timeout: 0.1) { answers.append($0) }

        waitUntil(5, shouldFail: true) { !answers.isEmpty }
        XCTAssertEqual(answers, [nil])
    }

    // MARK: - Private helpers

    private func loadForm(at address: String = "https://school.test/courses/1/discussion_topics/7/edit") {
        testee.removeFromSuperview()
        testee = CoreWebView(features: [.rememberFields])
        window.rootViewController?.view.addSubview(testee)
        testee.loadHTMLString("<body></body>", baseURL: URL(string: address))
        waitUntil(30, shouldFail: true) { !testee.isLoading }
    }

    private let touchEditor = "window.editor.getBody().dispatchEvent(new FocusEvent('focusin', { bubbles: true }))"

    private let openEditor = """
        const body = addFrame('<p>old text</p>', true)
        window.editor = {
            id: 'some id', initialized: true, isChanged: false, startContent: '<p></p>',
            getBody: () => body, getContent: () => body.innerHTML, isDirty() { return this.isChanged }
        }
        window.tinymce = { get: () => [window.editor] }
    """

    /// The script looks at the editor three times in a second.
    private func waitForTheScript() {
        let waited = expectation(description: "waited")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { waited.fulfill() }
        wait(for: [waited], timeout: 10)
    }

    /// The form of an answer, with the marks of Canvas (DiscussionEdit.tsx, RemovableItem.tsx).
    private func form(attachment: String, isSendOff: Bool = false, isHidden: Bool = false) -> String {
        """
        document.body.innerHTML = '<div data-testid="DiscussionEdit-container" style="display: \(isHidden ? "none" : "block")">\(attachment)'
            + '<button data-testid="DiscussionEdit-submit" \(isSendOff ? "disabled" : "")>some title</button></div>'
        addFrame('<p><br></p>', true)
        """
    }

    private func answer(after script: String, isSamePage: Bool = false) -> Bool? {
        let prepared = expectation(description: "prepared")
        testee.evaluateJavaScript("""
            (() => {
                if (!\(isSamePage)) {
                    document.body.innerHTML = ''
                    delete window.tinymce
                }
                const addFrame = (html, isEditor) => {
                    const frame = document.createElement('iframe')
                    document.body.append(frame)
                    const body = frame.contentDocument.body
                    body.innerHTML = html
                    if (isEditor) { body.contentEditable = 'true' }
                    return body
                }
                \(script)
                return true
            })()
        """) { result, error in
            XCTAssertEqual(result as? Bool, true, "\(String(describing: error))")
            prepared.fulfill()
        }
        wait(for: [prepared], timeout: 30)

        var answer: Bool?
        let answered = expectation(description: "answered")
        testee.askForUnsentText(timeout: 30) {
            answer = $0
            answered.fulfill()
        }
        wait(for: [answered], timeout: 30)
        return answer
    }
}
