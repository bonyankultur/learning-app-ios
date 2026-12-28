import XCTest

final class TabTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    /// If this one is red, iPadOS moves the focus itself, and our keys repair nothing.
    func test_1_withoutOurKeys_tabShouldNotReachTheNextField() {
        open("web")
        app.webViews.textFields["one"].tap()
        type("ab")
        press(.tab)
        XCTAssertFalse(state.contains("focus=two"), state)
        press(.tab, .shift)
    }

    func test_2_withOurKeys_tabShouldGoOneStepAndRound() {
        open("keys")
        app.webViews.textFields["one"].tap()
        type("ab")
        expect("focus=one moves=1 ")
        press(.tab)
        expect("focus=two moves=2 ")
        type("cd")
        expect(#"["ab","cd"]"#)
        press(.tab)
        expect("focus=send moves=3 ")
        press(.tab)
        expect("focus=one moves=4 ")
        press(.tab, .shift)
        expect("focus=send moves=5 ")
        press(.tab, .shift)
        expect("focus=two moves=6 ")
        type("e")
        expect("cde")
        press(.return)
        expect("sent=1 ")
    }

    func test_3_withOurKeys_whenNothingHasTheFocus_tabShouldGoToTheFirstField() {
        open("keys")
        press(.tab)
        expect("focus=one moves=1 ")
        type("ab")
        expect(#"["ab",""]"#)
    }

    /// As a fast hand types: no letter of the second field may stand in the first one.
    func test_5_withOurKeys_whenTypedWithoutAPause_shouldPutEachLetterInItsField() {
        open("keys")
        app.typeKey(.tab, modifierFlags: [])
        for letter in "abcd" { app.typeKey(String(letter), modifierFlags: []) }
        app.typeKey(.tab, modifierFlags: [])
        for letter in "efgh" { app.typeKey(String(letter), modifierFlags: []) }
        expect(#"["abcd","efgh"]"#)
        print("PROOF without a pause: \(state)")
    }

    /// Only tells what the system does with fields of its own.
    func test_4_fieldsOfTheSystem() {
        open("native")
        for field in ["line", "growing", "text"] {
            app.descendants(matching: .any)[field].firstMatch.tap()
            type("a")
            print("PROOF from \(field)")
            press(.tab)
        }
    }

    private var state: String { app.staticTexts["state"].label }

    private func open(_ page: String) {
        app.launchEnvironment["PAGE"] = page
        app.launch()
        XCTAssertTrue(app.staticTexts["state"].waitForExistence(timeout: 60))
        if page != "native" {
            XCTAssertTrue(app.webViews.textFields["one"].waitForExistence(timeout: 60))
            expect("focus=none")
        }
        print("PROOF open \(page): \(state)")
    }

    private func press(_ key: XCUIKeyboardKey, _ flags: XCUIElement.KeyModifierFlags = []) {
        app.typeKey(key, modifierFlags: flags)
        RunLoop.current.run(until: Date() + 1)
        print("PROOF \(key == .tab ? "Tab" : "Enter")\(flags == .shift ? " with Shift" : ""): \(state)")
    }

    private func type(_ letters: String) {
        for letter in letters { app.typeKey(String(letter), modifierFlags: []) }
        RunLoop.current.run(until: Date() + 1)
        print("PROOF typed \(letters): \(state)")
    }

    private func expect(_ part: String, line: UInt = #line) {
        let end = Date() + 10
        while !state.contains(part), Date() < end { RunLoop.current.run(until: Date() + 0.2) }
        XCTAssertTrue(state.contains(part), "\(part) is not in: \(state)", line: line)
    }
}
