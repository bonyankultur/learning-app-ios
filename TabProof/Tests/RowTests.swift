import XCTest

/// Prints where everything stands, and keeps pictures. Only "After" can be red: its buttons must stand as high as the tabs.
final class RowTests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchEnvironment["PAGE"] = "row"
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    func test_1_onItsSide() { look("side", .landscapeLeft) }
    func test_2_upright() { look("upright", .portrait) }

    private func look(_ way: String, _ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        app.launch()
        XCTAssertTrue(app.buttons["After"].firstMatch.waitForExistence(timeout: 60))

        for tab in ["Shared", "Before"] {
            app.buttons[tab].firstMatch.tap()
            keep("\(way)-\(tab)")
        }
        app.buttons["After"].firstMatch.tap()
        keep("\(way)-After")
        let tabs = app.buttons["After"].firstMatch.frame.midY
        for name in ["menu", "column", "today", "add"] {
            XCTAssertEqual(app.buttons[name].firstMatch.frame.midY, tabs, accuracy: 6, "\(way): \(name)")
        }
        XCTAssertLessThan(app.staticTexts["some month"].firstMatch.frame.minY, tabs + 60, way)

        app.buttons["open event"].firstMatch.tap()
        keep("\(way)-After-event")
        app.buttons["column"].firstMatch.tap()
        keep("\(way)-After-closed")
        app.buttons["column"].firstMatch.tap()
        keep("\(way)-After-open")
        XCTAssertTrue(app.staticTexts["some month"].firstMatch.isHittable, way)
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
