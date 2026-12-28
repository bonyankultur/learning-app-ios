import XCTest

/// Prints where everything stands, and keeps pictures. One test for each way, so that a red one says which way is wrong.
final class RowTests: XCTestCase {

    private var app: XCUIApplication!
    private static let columnButton = "TabWithColumns.columnButton"

    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    /// The first start on a slow Mac can take longer than the system waits. It must not cost the test of a way.
    func test_0_start() {
        XCTExpectFailure("a slow Mac", options: .nonStrict()) { app.launch() }
    }

    func test_1_double() { look("Double", ["menu", "today", "add"]) }
    func test_2_hosted() { look("Hosted", ["menu", "add"]) }
    /// This one is in the app.
    func test_3_classic() { look("Classic", ["menu", "today", "add"]) }

    private func look(_ way: String, _ buttons: [String]) {
        app.launch()
        XCTAssertTrue(app.buttons[way].firstMatch.waitForExistence(timeout: 60))
        app.buttons[way].firstMatch.tap()

        checkRow("\(way)-open", buttons)
        app.buttons["open event"].firstMatch.tap()
        checkRow("\(way)-event", buttons)
        XCTAssertEqual(app.buttons[Self.columnButton].firstMatch.label, "Hide List", way)
        app.buttons[Self.columnButton].firstMatch.tap()
        checkRow("\(way)-closed", buttons)
        XCTAssertEqual(app.buttons[Self.columnButton].firstMatch.label, "Show List", way)
        app.buttons[Self.columnButton].firstMatch.tap()
        checkRow("\(way)-open-again", buttons)
        XCTAssertEqual(app.buttons[Self.columnButton].firstMatch.label, "Hide List", way)
        XCTAssertTrue(app.staticTexts["some month"].firstMatch.isHittable, "\(way): the left column is back")

        // The way of the system shows if the event is still there in a narrow window, and how to go back from it.
        app.buttons["width"].firstMatch.tap()
        keep("\(way)-narrow")
        XCTAssertFalse(app.buttons[Self.columnButton].firstMatch.isHittable, "\(way): no column button in a narrow window")
        // Only one bar, at the top of the page.
        XCTAssertLessThan(app.buttons["edit"].firstMatch.frame.midY, 80, "\(way), narrow: edit")
        if !app.staticTexts["some month"].firstMatch.isHittable { app.buttons["BackButton"].firstMatch.tap() }
        keep("\(way)-narrow-list")
        for name in buttons {
            XCTAssertEqual(places(of: name).count, 1, "\(way), narrow: \(name)")
            XCTAssertLessThan(places(of: name).first?.midY ?? 999, 80, "\(way), narrow: \(name)")
        }

        app.buttons["width"].firstMatch.tap()
        checkRow("\(way)-wide-again", buttons)
        XCTAssertLessThan(app.staticTexts["some month"].firstMatch.frame.midY, 110, "\(way): the left column begins below the row")

        // Once more, now without a page that moves between the columns, and a turn of the device in between.
        app.buttons["width"].firstMatch.tap()
        keep("\(way)-narrow-twice")
        app.buttons["width"].firstMatch.tap()
        XCUIDevice.shared.orientation = .portrait
        checkRow("\(way)-upright", buttons)
        XCTAssertLessThan(app.staticTexts["some month"].firstMatch.frame.midY, 110, "\(way), upright: the left column begins below the row")

        // Does another tab heal what is wrong here?
        app.buttons[way == "Hosted" ? "Double" : "Hosted"].firstMatch.tap()
        keep("\(way)-other-tab")
        app.buttons[way].firstMatch.tap()
        keep("\(way)-back-in-the-tab")
    }

    private func checkRow(_ name: String, _ buttons: [String]) {
        keep(name)
        let tabs = app.buttons["Classic"].firstMatch.frame.midY
        for button in buttons + [Self.columnButton] {
            let places = places(of: button)
            XCTAssertEqual(places.count, 1, "\(name): \(button)")
            XCTAssertEqual(places.first?.midY ?? 0, tabs, accuracy: 6, "\(name): \(button)")
        }
        for button in ["Show Sidebar", "Hide Sidebar", "ToggleSidebar"] {
            XCTAssertFalse(app.buttons[button].firstMatch.exists, "\(name): \(button)")
        }
    }

    private func places(of button: String) -> [CGRect] {
        app.buttons.matching(identifier: button).allElementsBoundByIndex.filter { $0.isHittable }.map { $0.frame }
    }

    private func keep(_ name: String) {
        RunLoop.current.run(until: Date() + 1.5)
        let places = (app.buttons.allElementsBoundByIndex + app.staticTexts.allElementsBoundByIndex)
            .filter { !$0.label.isEmpty }
            .map { "\($0.label) x\(Int($0.frame.midX)) y\(Int($0.frame.midY))" }
        print("PROOF \(name): \(places.joined(separator: ", "))")
        guard let folder = ProcessInfo.processInfo.environment["PICTURES"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }
}
