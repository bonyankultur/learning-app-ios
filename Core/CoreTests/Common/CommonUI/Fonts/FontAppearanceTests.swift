//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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
import XCTest

class FontAppearanceTests: XCTestCase {

    func testBarButtonItemFont() {
        Appearance.update()
        XCTAssertEqual(UIBarButtonItem.appearance(whenContainedInInstancesOf: [UINavigationBar.self]).titleTextAttributes(for: .normal)![.font] as! UIFont, UIFont.scaledNamedFont(.regular17))
    }

    func testSegmentedControlFont() {
        Appearance.update()
        XCTAssertEqual(UISegmentedControl.appearance().titleTextAttributes(for: .normal)![.font] as! UIFont, UIFont.scaledNamedFont(.regular13))
        XCTAssertEqual(UISegmentedControl.appearance().titleTextAttributes(for: .selected)![.font] as! UIFont, UIFont.scaledNamedFont(.bold13))
    }

    func test_update_shouldGiveQuestionsTheColourOfTheThemeAlsoWhenItComesLater() {
        let oldBrand = Brand.shared
        defer { Brand.shared = oldBrand }

        Appearance.update()
        Brand.shared = .beforeTheme(schoolColor: UIColor(hexString: "#0F5F63"))

        let tint = UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor
        XCTAssertEqual(tint?.hexString(for: .light), Brand.shared.primary.hexString(for: .light))
        // White words on a filled button, and before iOS 26 coloured words on a dark ground
        var other = UIColor.tertiarySystemBackground.variantForDarkMode
        if #available(iOS 26, *) { other = .white }
        XCTAssertGreaterThanOrEqual(tint?.variantForDarkMode.contrast(against: other) ?? 0, 4.5)
    }
}
