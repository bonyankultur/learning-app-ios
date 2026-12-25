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
@testable import Parent
import TestsFoundation
import XCTest

/// The title of a parent's course page was missing twice: its text was there, but it had no width or the colour of the bar. Tests that
/// ask only the title view did not see it. So these open the page as the app does, and look at the picture of the bar.
final class CourseDetailsTitleTests: ParentTestCase {

    /// As the first page of a parent: it has a header of its own, and shows the bar again when another page comes.
    private final class PageWithoutBar: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            navigationController?.setNavigationBarHidden(true, animated: true)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            navigationController?.setNavigationBarHidden(false, animated: true)
        }
    }

    private static let title = "some course · class 1"

    private var window: UIWindow!

    override func setUp() {
        super.setUp()
        // Without the animations, the bar and the page come in another order than in the app.
        UIView.setAnimationsEnabled(true)
        window = UIWindow(frame: UIScreen.main.bounds)
    }

    override func tearDown() {
        window.isHidden = true
        window.rootViewController = nil
        window = nil
        UIView.setAnimationsEnabled(false)
        super.tearDown()
    }

    func test_title_whenOpenedFromPageWithoutBar_shouldBeReadable() throws {
        try checkTitle(from: { PageWithoutBar() }, style: .light)
        try checkTitle(from: { PageWithoutBar() }, style: .dark)
    }

    func test_title_whenOpenedFromPageWithBar_shouldBeReadable() throws {
        try checkTitle(from: { UIViewController() }, style: .light)
        try checkTitle(from: { UIViewController() }, style: .dark)
    }

    // MARK: - Private helpers

    /// The first page has mostly saved the course before. After a tap on a push, it can also be new for the phone.
    private func checkTitle(from makeFirstPage: () -> UIViewController, style: UIUserInterfaceStyle, line: UInt = #line) throws {
        try checkTitle(from: makeFirstPage, style: style, isCourseSaved: false, line: line)
        try checkTitle(from: makeFirstPage, style: style, isCourseSaved: true, line: line)
    }

    private func checkTitle(from makeFirstPage: () -> UIViewController, style: UIUserInterfaceStyle, isCourseSaved: Bool, line: UInt) throws {
        let name = "\(style == .dark ? "dark" : "light"), course saved: \(isCourseSaved)"
        TestsFoundation.singleSharedTestDatabase = resetSingleSharedTestDatabase()
        env.database = TestsFoundation.singleSharedTestDatabase
        let apiCourse = APICourse.make(id: "42", name: "some course", course_code: "code 1/some subject")
        Course.make(from: .make(id: "7", name: "class 1", course_code: "code 1"))
        if isCourseSaved { Course.make(from: apiCourse) }
        let answer = api.mock(GetCourseRequest(courseID: "42"), value: apiCourse)
        answer.suspend()

        // WHEN the page opens, and the answer of the server comes after that
        let navigation = CoreNavigationController(rootViewController: makeFirstPage())
        window.rootViewController = navigation
        window.overrideUserInterfaceStyle = style
        window.makeKeyAndVisible()
        waitUntilStill(navigation)
        let page = CourseDetailsViewController.create(courseID: "42", studentID: "1", env: env)
        navigation.pushViewController(page, animated: true)
        waitUntilStill(navigation)
        answer.resume()
        waitUntil(2) { page.title == Self.title }
        waitUntilStill(navigation)

        // THEN the text is in the bar, and all of it has room
        let bar = navigation.navigationBar
        XCTAssertEqual(navigation.isNavigationBarHidden, false, name, line: line)
        let label = try XCTUnwrap(bar.visibleLabel(with: Self.title), "no title, \(name)", line: line)
        // A long title may shrink to 80 %.
        XCTAssertGreaterThanOrEqual(label.bounds.width, (label.intrinsicContentSize.width * 0.8).rounded(.down), name, line: line)
        let place = label.convert(label.bounds, to: bar)
        XCTAssertEqual(bar.bounds.insetBy(dx: -1, dy: -1).contains(place), true, "\(place) is not in the bar, \(name)", line: line)

        // THEN it can be read on the colour that is really behind it
        let contrast = highestContrast(in: label.convert(label.bounds, to: window))
        XCTAssertGreaterThanOrEqual(contrast, 4.5, name, line: line)
    }

    private func waitUntilStill(_ navigation: UINavigationController) {
        waitUntil(3) { navigation.topViewController?.viewIfLoaded?.window != nil && navigation.transitionCoordinator == nil }
        // The bar lays its title out after the transition.
        RunLoop.current.run(until: Date() + 0.3)
        window.layoutIfNeeded()
    }

    /// Between the colour that most of the area has and any other colour in it. 1 means that the area has only one colour.
    private func highestContrast(in area: CGRect) -> CGFloat {
        let area = area.integral
        guard area.width >= 1, area.height >= 1 else { return 1 }
        let picture = UIGraphicsImageRenderer(size: area.size).image { _ in
            let frame = window.bounds.offsetBy(dx: -area.minX, dy: -area.minY)
            window.drawHierarchy(in: frame, afterScreenUpdates: true)
        }
        let colours = picture.coloursByCount
        guard let ground = colours.max(by: { $0.value < $1.value })?.key else { return 1 }
        return colours.keys.map { UIColor(intValue: $0).contrast(against: UIColor(intValue: ground)) }.max() ?? 1
    }
}

private extension UIView {

    func visibleLabel(with text: String) -> UILabel? {
        guard !isHidden, alpha > 0.01 else { return nil }
        if let label = self as? UILabel, label.text == text, bounds.width > 0, bounds.height > 0 { return label }
        return subviews.lazy.compactMap { $0.visibleLabel(with: text) }.first
    }
}

private extension UIImage {

    /// How often each colour is in the picture. The key is as in `UIColor(intValue:)`.
    var coloursByCount: [UInt32: Int] {
        guard let cgImage else { return [:] }
        let width = cgImage.width, height = cgImage.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return stride(from: 0, to: bytes.count, by: 4).reduce(into: [:]) { counts, start in
            let colour = 0xff000000 | UInt32(bytes[start]) << 16 | UInt32(bytes[start + 1]) << 8 | UInt32(bytes[start + 2])
            counts[colour, default: 0] += 1
        }
    }
}
