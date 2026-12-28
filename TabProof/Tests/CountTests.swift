import XCTest

/// Counts how often the keys work after the app has chosen the first field, each time in a new start of the app. No test is red: each start ends
/// with a line that begins with RUN, and the end has the sums. It stops by itself before the Mac has worked too long.
///
/// The proof that was red had two things that the good one did not have: Enter before the first Tab, and a page that does not listen to keys. So
/// both change here too. The page notes the real times.
final class CountTests: XCTestCase {

    private var app: XCUIApplication!
    private var end = Date()
    private var sums: [String: (good: Int, all: Int)] = [:]

    override func setUp() {
        continueAfterFailure = true
        _ = Self.waitForNothing
        app = XCUIApplication()
    }

    /// The first start on a slow Mac can take longer than the system waits.
    func test_0_start() {
        XCTExpectFailure("a slow Mac", options: .nonStrict()) { app.launch() }
    }

    /// One line after about a minute shows if the way of this test works on this Mac.
    func test_1_first() {
        end = Date() + 60
        let start = Date()
        run("tap", pause: 0.3, hears: true)
        print("PROOF FIRST took \(Int(Date().timeIntervalSince(start))) s")
    }

    func test_2_count() {
        end = Date() + 10 * 60
        let ways = ["keyboardFirst", "giveAway", "pageHelps"]
        // Quick and slow, and for each of them a page that listens and one that does not. The ways take turns, so a slow Mac hits all of them.
        for round in 1...8 {
            for way in ways { run(way, pause: round.isMultiple(of: 2) ? 1 : 0.3, hears: (round - 1) / 2 % 2 == 0) }
            if round == 2 { for way in ways { run(way, pause: 0.3, hears: false, isEnterFirst: true) } }
        }
        run("tap", pause: 1, hears: false)
        for way in ways { run(way, pause: 0.3, hears: true, isEnterFirst: true) }
        for (name, sum) in sums.sorted(by: { $0.key < $1.key }) { print("PROOF SUM \(name): \(sum.good) of \(sum.all)") }
    }

    private func run(_ way: String, pause: TimeInterval, hears: Bool, isEnterFirst: Bool = false) {
        let name = way + (isEnterFirst ? ", Enter first" : "")
        let kind = "\(name), \(pause < 1 ? "quick" : "slow"), hears=\(hears)"
        guard Date() < end else { return print("PROOF LEFT OUT, no time: \(kind)") }
        app.launchEnvironment = ["PAGE": way, "HEARS": "\(hears)"]
        app.launch()
        guard app.staticTexts["page"].firstMatch.waitForExistence(timeout: 30) else { return print("PROOF RUN \(kind): the app did not start") }
        for _ in 0..<30 where !page.contains("focus=") { wait(0.5) }
        // Nobody waits for the app any more, so the test gives it a moment itself.
        wait(1)

        if isEnterFirst {
            app.typeKey(.enter, modifierFlags: [])
            wait(1)
        }
        let sentFirst = page.contains("sent=1")
        var first = "yes"
        if way == "tap" {
            app.webViews.textFields["one"].firstMatch.tap()
            first = has("focus=one ") ? "yes" : "no"
        } else {
            first = tab(to: "one", pause)
        }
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
        app.typeKey(.enter, modifierFlags: [])
        let sent = has("sent=\(isEnterFirst && sentFirst ? 2 : 1)") ? "yes" : "no"
        print("PROOF RUN \(kind): good=\(isGood) first=\(first) letters=\(letters) Tab=\(next) Shift-Tab=\(back) Enter=\(sent) | \(page)")
    }

    // MARK: - Private helpers

    /// XCTest waits up to a minute before and after each key until the app is quiet. Only a proof may switch that off: the name is Apple's own.
    private static let waitForNothing: Void = {
        let nothing: @convention(block) (AnyObject) -> Void = { _ in }
        let names = ["waitForQuiescenceIncludingAnimationsIdle:", "waitForQuiescenceIncludingAnimationsIdle:isPreEvent:"]
        let methods = names.compactMap { class_getInstanceMethod(NSClassFromString("XCUIApplicationProcess"), NSSelectorFromString($0)) }
        methods.forEach { method_setImplementation($0, imp_implementationWithBlock(nothing)) }
        print("PROOF WAIT switched off: \(methods.count) of \(names.count)")
    }()

    private var page: String { app.staticTexts["page"].firstMatch.label }

    private func wait(_ seconds: TimeInterval) { if seconds > 0 { RunLoop.current.run(until: Date() + seconds) } }

    /// Without looking at capitals: the simulator can begin a text with one.
    private func has(_ part: String) -> Bool {
        for _ in 0..<5 where !page.lowercased().contains(part) { wait(0.2) }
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
