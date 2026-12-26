//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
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

import TestsFoundation
import XCTest
@testable import Core

class TitleSubtitleViewTests: XCTestCase {
    func testCreate() {
        let view = TitleSubtitleView.create()
        XCTAssertEqual(view.titleLabel.text, "")
        XCTAssertEqual(view.subtitleLabel.text, "")
    }

    func testRecreate() {
        let view = TitleSubtitleView.create()
        view.title = "t"
        view.subtitle = "s"
        let copy = view.recreate()
        XCTAssertEqual(copy.title, "t")
        XCTAssertEqual(copy.subtitle, "s")
    }

    func testTitle() {
        let view = TitleSubtitleView.create()
        XCTAssertEqual(view.title, view.titleLabel?.text)
        view.title = "title"
        XCTAssertEqual(view.title, "title")
        XCTAssertEqual(view.titleLabel?.text, "title")
    }

    func testSubtitle() {
        let view = TitleSubtitleView.create()
        XCTAssertEqual(view.subtitle, view.subtitleLabel?.text)
        view.subtitle = "subtitle"
        XCTAssertEqual(view.subtitle, "subtitle")
        XCTAssertEqual(view.subtitleLabel?.text, "subtitle")
    }

    func test_keepsEndOfTitle_shouldShrinkAndThenCutTheMiddle() {
        let view = TitleSubtitleView.create()
        XCTAssertEqual(view.titleLabel.lineBreakMode, .byTruncatingTail)
        XCTAssertEqual(view.titleLabel.adjustsFontSizeToFitWidth, false)

        view.keepsEndOfTitle = true

        XCTAssertEqual(view.titleLabel.lineBreakMode, .byTruncatingMiddle)
        XCTAssertEqual(view.titleLabel.adjustsFontSizeToFitWidth, true)
        XCTAssertEqual(view.titleLabel.minimumScaleFactor, 0.8, accuracy: 0.001)
        XCTAssertEqual(view.recreate().keepsEndOfTitle, true)
    }

    func test_show_whenTextComesAfterTheBar_shouldHaveRoomForTheText() {
        let page = UIViewController()
        let window = UIWindow.inTestScene(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UINavigationController(rootViewController: page)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        let view = TitleSubtitleView.create()
        view.keepsEndOfTitle = true

        // WHEN there is no text yet
        view.show(title: nil, in: page.navigationItem)
        // THEN
        XCTAssertEqual(page.navigationItem.titleView, nil)

        // WHEN the text comes
        view.show(title: "short", in: page.navigationItem)
        window.layoutIfNeeded()
        // THEN
        XCTAssertEqual(page.navigationItem.titleView, view)
        XCTAssertGreaterThanOrEqual(view.titleLabel.frame.width.rounded(.up), view.titleLabel.intrinsicContentSize.width.rounded(.down))
        XCTAssertGreaterThan(view.titleLabel.frame.width, 0)

        // WHEN a longer text comes
        view.show(title: "some course · class 1", in: page.navigationItem)
        window.layoutIfNeeded()
        // THEN
        XCTAssertGreaterThanOrEqual(view.titleLabel.frame.width.rounded(.up), view.titleLabel.intrinsicContentSize.width.rounded(.down))
    }

    func test_create_shouldNotHaveWhiteTextOnTheWhiteBar() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("The bars have a colour before iOS 26.") }
        let view = TitleSubtitleView.create()

        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            XCTAssertEqual(
                view.titleLabel.textColor.resolvedColor(with: traits).hexString,
                UIColor.textDarkest.resolvedColor(with: traits).hexString
            )
        }
    }

    func testTintColorDidChange() {
        let view = TitleSubtitleView.create()
        view.tintColor = .red
        view.tintColorDidChange()

        if #unavailable(iOS 26) {
            XCTAssertEqual(view.titleLabel.textColor, .red)
            XCTAssertEqual(view.subtitleLabel.textColor, .red)
        }
    }
}
