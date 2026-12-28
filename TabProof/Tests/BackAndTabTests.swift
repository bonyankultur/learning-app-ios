import XCTest

/// Two questions with real presses. Is the menu of the back button away with a button of our own, and which way back does the system take from its
/// menu? And does one command for the first Tab open the way through a web page?
final class BackAndTabTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    /// The first start on a slow Mac can take longer than the system waits.
    func test_0_start() {
        XCTExpectFailure("a slow Mac", options: .nonStrict()) { app.launch() }
    }

    func test_1_menu_shouldNotComeWithOurButton() {
        open("no menu")
        let back = app.navigationBars.buttons.firstMatch
        print("PROOF back button: \(back.label.debugDescription)")
        back.press(forDuration: 1.5)
        picture("our-button")
        XCTAssertFalse(app.buttons["some class"].firstMatch.waitForExistence(timeout: 3), "the menu is there")
        tell("our button, long press")
        // Close what could be open, then a short tap must still ask.
        app.staticTexts["state"].firstMatch.tap()
        back.tap()
        tell("our button, tap")
        XCTAssertTrue(state.contains("action"), state)
    }

    func test_2_menu_theWayOfTheSystem() {
        open("menu")
        app.navigationBars.buttons.firstMatch.press(forDuration: 1.5)
        picture("button-of-the-system")
        let choice = app.buttons["some class"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "the menu of the system")
        if choice.exists { choice.tap() }
        tell("choice in the menu of the system")
    }

    func test_3_firstTab() {
        open("web")
        _ = app.webViews.textFields["one"].waitForExistence(timeout: 30)
        wait()
        press(.return, "Enter before the first Tab")
        XCTAssertTrue(state.contains("sent=0"), state)
        press(.tab, "first Tab")
        picture("first-tab")
        expect("focus=one")
        type("a")
        press(.tab, "Tab")
        expect("focus=two")
        type("b")
        expect(#"["a","b"]"#)
        press(.tab, "Shift-Tab", .shift)
        expect("focus=one")
        type("c")
        expect(#"["ac","b"]"#)
        press(.return, "Enter")
        expect("sent=1 ")
    }

    // MARK: - Private helpers

    private var state: String { app.staticTexts["state"].firstMatch.label }

    private func open(_ page: String) {
        app.launchEnvironment["PAGE"] = page
        app.launch()
        XCTAssertTrue(app.staticTexts["state"].firstMatch.waitForExistence(timeout: 60))
        wait()
    }

    private func wait() { RunLoop.current.run(until: Date() + 0.8) }

    private func tell(_ what: String) {
        wait()
        print("PROOF \(what): \(state.debugDescription)")
    }

    private func press(_ key: XCUIKeyboardKey, _ name: String, _ flags: XCUIElement.KeyModifierFlags = []) {
        app.typeKey(key, modifierFlags: flags)
        tell(name)
    }

    private func type(_ letter: String) {
        app.typeKey(letter, modifierFlags: [])
        tell("typed \(letter)")
    }

    private func expect(_ part: String, line: UInt = #line) {
        for _ in 0..<3 where !state.lowercased().contains(part) { wait() }
        XCTAssertTrue(state.lowercased().contains(part), "\(part) is not in: \(state)", line: line)
    }

    private func picture(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["PICTURES"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }
}
