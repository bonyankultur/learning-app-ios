import XCTest

/// After our choice of the first field, letters arrive, but Tab, Shift-Tab and Enter do nothing. Why, and does another way of the choice work?
/// Each way is one test. No test is red: each one ends with a line that begins with VERDICT.
final class WhyTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    /// The first start on a slow Mac can take longer than the system waits.
    func test_0_start() {
        XCTExpectFailure("a slow Mac", options: .nonStrict()) { app.launch() }
    }

    func test_1_tap() { press("tap") }
    func test_2_keyboardFirst() { press("keyboardFirst") }
    func test_3_scriptOnly() { press("scriptOnly") }
    func test_4_scriptFirst() { press("scriptFirst") }
    func test_5_giveAway() { press("giveAway") }
    func test_6_neverOurs() { press("neverOurs") }
    func test_7_pageHelps() { press("pageHelps") }

    private func press(_ way: String) {
        app.launchEnvironment["PAGE"] = way
        app.launch()
        let field = app.webViews.textFields["one"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 60))
        wait()
        tell(way, "start")

        if way == "tap" {
            field.tap()
            tell(way, "a finger")
        } else {
            key(way, .tab, "first Tab")
        }
        let first = page.contains("focus=one")
        letter(way, "a")
        let letters = page.lowercased().contains(#"["a",""]"#)
        key(way, .tab, "Tab")
        let next = page.contains("focus=two")
        letter(way, "b")
        key(way, .tab, "Shift-Tab", .shift)
        let back = next && page.contains("focus=one")
        letter(way, "c")
        key(way, .return, "Enter")
        let sent = page.contains("sent=1 ")
        print("PROOF VERDICT \(way): first=\(first) letters=\(letters) Tab=\(next) Shift-Tab=\(back) Enter=\(sent)")
    }

    // MARK: - Private helpers

    private var page: String { app.staticTexts["page"].firstMatch.label }

    private func wait() { RunLoop.current.run(until: Date() + 0.8) }

    private func tell(_ way: String, _ what: String) {
        wait()
        print("PROOF \(way), \(what): \(page) | \(app.staticTexts["app"].firstMatch.label)")
    }

    private func key(_ way: String, _ key: XCUIKeyboardKey, _ name: String, _ flags: XCUIElement.KeyModifierFlags = []) {
        app.typeKey(key, modifierFlags: flags)
        tell(way, name)
    }

    private func letter(_ way: String, _ letter: String) {
        app.typeKey(letter, modifierFlags: [])
        tell(way, "letter \(letter)")
    }
}
