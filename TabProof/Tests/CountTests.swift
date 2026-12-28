import XCTest

/// Counts how often the keys work after the app has chosen the first field, each time in a new start of the app. No test is red: each start ends
/// with a line that begins with RUN, and the end has the sums. It stops by itself before the Mac has worked too long.
///
/// The proof that was red had two things that the good one did not have: Enter before the first Tab, and a page that does not listen to keys. So
/// both change here too. The test tool waits after each key, so "quick" only means without a wait of ours. The page notes the real times.
final class CountTests: XCTestCase {

    private var app: XCUIApplication!
    private var end = Date()
    private var enter: String?
    private var sums: [String: (good: Int, all: Int)] = [:]

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    /// The first start on a slow Mac can take longer than the system waits.
    func test_0_start() {
        XCTExpectFailure("a slow Mac", options: .nonStrict()) { app.launch() }
    }

    func test_1_count() {
        end = Date() + 10 * 60
        let ways = ["keyboardFirst", "giveAway", "pageHelps"]
        run("tap", pause: 0, hears: true)
        // Quick and slow, and for each of them a page that listens and one that does not. The ways take turns, so a slow Mac hits all of them.
        for round in 1...8 {
            for way in ways { run(way, pause: round.isMultiple(of: 2) ? 1 : 0, hears: (round - 1) / 2 % 2 == 0) }
            if round == 2 { for way in ways { run(way, pause: 0, hears: false, isEnterFirst: true) } }
        }
        run("tap", pause: 1, hears: false)
        for way in ways { run(way, pause: 0, hears: true, isEnterFirst: true) }
        for (name, sum) in sums.sorted(by: { $0.key < $1.key }) { print("PROOF SUM \(name): \(sum.good) of \(sum.all)") }
    }

    private func run(_ way: String, pause: TimeInterval, hears: Bool, isEnterFirst: Bool = false) {
        let name = way + (isEnterFirst ? ", Enter first" : "")
        let kind = "\(name), \(pause == 0 ? "quick" : "slow"), hears=\(hears)"
        guard Date() < end else { return print("PROOF LEFT OUT, no time: \(kind)") }
        app.launchEnvironment = ["PAGE": way, "HEARS": "\(hears)"]
        app.launch()
        guard app.staticTexts["page"].firstMatch.waitForExistence(timeout: 30) else { return print("PROOF RUN \(kind): the app did not start") }
        for _ in 0..<30 where !page.contains("focus=") { wait(0.5) }

        if isEnterFirst {
            app.typeKey(.return, modifierFlags: [])
            wait(pause)
        }
        var first = "yes"
        if way == "tap" { app.webViews.textFields["one"].firstMatch.tap() } else { first = tab(to: "one", pause) }
        letter("a", pause)
        let next = tab(to: "two", pause)
        letter("b", pause)
        // Without the step forward, the first field has the focus all the time.
        let back = next == "no" ? "no" : tab(to: "one", pause, .shift)
        letter("c", pause)
        let letters = has(#"["ac","b"]"#)
        let isGood = [first, next, back] == ["yes", "yes", "yes"] && letters
        let sum = sums[name] ?? (0, 0)
        sums[name] = (sum.good + (isGood ? 1 : 0), sum.all + 1)
        if way == "tap", enter == nil { findEnter() }
        var sent = "left out"
        if let enter {
            if !page.contains("sent=1") { app.typeKey(enter, modifierFlags: []) }
            sent = has("sent=1") ? "yes" : "no"
        }
        print("PROOF RUN \(kind): good=\(isGood) first=\(first) letters=\(letters) Tab=\(next) Shift-Tab=\(back) Enter=\(sent) | \(page)")
    }

    /// Enter was not heard after a finger either, so perhaps this tool has another name for the key.
    private func findEnter() {
        for (name, key) in [("enter", XCUIKeyboardKey.enter.rawValue), ("return", "\r"), ("new line", "\n")] {
            app.typeKey(key, modifierFlags: [])
            let isSent = has("sent=1")
            print("PROOF ENTER \(name): sent=\(isSent) | \(page)")
            if isSent { return enter = key }
        }
    }

    // MARK: - Private helpers

    private var page: String { app.staticTexts["page"].firstMatch.label }

    private func wait(_ seconds: TimeInterval) { if seconds > 0 { RunLoop.current.run(until: Date() + seconds) } }

    /// Without looking at capitals: the simulator can begin a text with one.
    private func has(_ part: String) -> Bool {
        if page.lowercased().contains(part) { return true }
        wait(0.6)
        return page.lowercased().contains(part)
    }

    private func letter(_ letter: String, _ pause: TimeInterval) {
        app.typeKey(letter, modifierFlags: [])
        wait(pause)
    }

    /// - returns: "yes", or "second" if only one more press has done it, or "no".
    private func tab(to field: String, _ pause: TimeInterval, _ flags: XCUIElement.KeyModifierFlags = []) -> String {
        for answer in ["yes", "second"] {
            app.typeKey(.tab, modifierFlags: flags)
            if has("focus=\(field) ") {
                wait(pause)
                return answer
            }
        }
        return "no"
    }
}
