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

import XCTest
@testable import Core

class BrandTests: XCTestCase {
    func testColor() {
        XCTAssertEqual(Brand.shared.color("buttonPrimaryBackground")!.hexString, Brand.shared.buttonPrimaryBackground.hexString)
        XCTAssertEqual(Brand.shared.color("buttonPrimaryText")!.hexString, Brand.shared.buttonPrimaryText.hexString)
        XCTAssertEqual(Brand.shared.color("buttonSecondaryBackground")!.hexString, Brand.shared.buttonSecondaryBackground.hexString)
        XCTAssertEqual(Brand.shared.color("buttonSecondaryText")!.hexString, Brand.shared.buttonSecondaryText.hexString)
        XCTAssertEqual(Brand.shared.color("fontColorDark")!.hexString, Brand.shared.fontColorDark.hexString)
        XCTAssertEqual(Brand.shared.color("headerImageBackground")!.hexString, Brand.shared.headerImageBackground.hexString)
        XCTAssertEqual(Brand.shared.color("linkColor")!.hexString, Brand.shared.linkColor.hexString)
        XCTAssertEqual(Brand.shared.color("navBackground")!.hexString, Brand.shared.navBackground.hexString)
        XCTAssertEqual(Brand.shared.color("navBadgeBackground")!.hexString, Brand.shared.navBadgeBackground.hexString)
        XCTAssertEqual(Brand.shared.color("navBadgeText")!.hexString, Brand.shared.navBadgeText.hexString)
        XCTAssertEqual(Brand.shared.color("navIconFill")!.hexString, Brand.shared.navIconFill.hexString)
        XCTAssertEqual(Brand.shared.color("navIconFillActive")!.hexString, Brand.shared.navIconFillActive.hexString)
        XCTAssertEqual(Brand.shared.color("navTextColor")!.hexString, Brand.shared.navTextColor.hexString)
        XCTAssertEqual(Brand.shared.color("navTextColorActive")!.hexString, Brand.shared.navTextColorActive.hexString)
        XCTAssertEqual(Brand.shared.color("primary")!.hexString, Brand.shared.primary.hexString)
        XCTAssertEqual(Brand.shared.color("textDark"), .textDark)
        XCTAssertNil(Brand.shared.color("not a real name"))
    }

    func testHeaderImageView() {
        let headerImage = UIImage.addImageLine
        Brand.shared.headerUIImage = headerImage
        let view = Brand.shared.headerImageView()
        view.layoutIfNeeded()
        XCTAssertEqual(view.backgroundColor!.hexString, Brand.shared.headerImageBackground.hexString)
        XCTAssertEqual(view.frame, CGRect(x: 0, y: 0, width: 44, height: 44))
        XCTAssertEqual((view as? UIImageView)?.image, headerImage)
        XCTAssertTrue(view.accessibilityElementsHidden)
    }

    func test_headerImage_whenThereIsNoDarkImage_shouldKeepImageAndItsGround() {
        Brand.shared.headerUIImage = makeImage(width: 100, height: 100)
        Brand.shared.darkHeaderUIImage = nil

        XCTAssertEqual(Brand.shared.headerImageGround.hexString, Brand.shared.headerImageBackground.hexString)
        XCTAssertEqual((Brand.shared.headerImageView() as? UIImageView)?.image, Brand.shared.headerUIImage)
    }

    func test_headerImage_whenThereIsDarkImage_shouldFollowTheModeWithClearGround() {
        let lightImage = makeImage(width: 100, height: 100)
        let darkImage = makeImage(width: 200, height: 100)
        Brand.shared.headerUIImage = lightImage
        Brand.shared.darkHeaderUIImage = darkImage
        defer { Brand.shared.darkHeaderUIImage = nil }

        XCTAssertEqual(Brand.shared.headerImageGround, .clear)
        XCTAssertEqual(Brand.shared.headerImage(for: .light), lightImage.asImage)
        XCTAssertEqual(Brand.shared.headerImage(for: .dark), darkImage.asImage)
        let asset = (Brand.shared.headerImageView() as? UIImageView)?.image?.imageAsset
        XCTAssertEqual(asset?.image(with: UITraitCollection(userInterfaceStyle: .light)).size, lightImage.size)
        XCTAssertEqual(asset?.image(with: UITraitCollection(userInterfaceStyle: .dark)).size, darkImage.size)
    }

    func test_headerImageSize_shouldFollowTheShapeOfTheImage() {
        // WHEN the image is a word
        Brand.shared.headerUIImage = makeImage(width: 300, height: 100)
        // THEN
        XCTAssertEqual(Brand.shared.headerImageSize, CGSize(width: 132, height: 44))

        // WHEN the image is too wide for the bar
        Brand.shared.headerUIImage = makeImage(width: 1000, height: 100)
        // THEN
        XCTAssertEqual(Brand.shared.headerImageSize, CGSize(width: 160, height: 44))
    }

    func test_headerImageView_whenSchoolHasNoImage_shouldBeText() {
        Brand.shared.headerUIImage = nil
        XCTAssert(Brand.shared.headerImageView() is UILabel)
    }

    // MARK: - Ground for white text

    func test_primaryGround_shouldBeReadableInLightAndDarkMode() {
        // A dark, a middle and a light colour of a school
        for primary in ["#0F5F63", "#008EE2", "#FFD54A"] {
            let testee = Brand.beforeTheme(schoolColor: UIColor(hexString: primary)).primaryGround

            XCTAssertGreaterThanOrEqual(UIColor.white.contrast(against: testee.variantForLightMode), 4.5, primary)
            XCTAssertGreaterThanOrEqual(UIColor.white.contrast(against: testee.variantForDarkMode), 4.5, primary)
            // Also a surface without text must stand out from a dark page
            XCTAssertGreaterThanOrEqual(testee.variantForDarkMode.contrast(against: .backgroundLightest.variantForDarkMode), 3, primary)
        }
    }

    // MARK: - Before the theme

    func test_beforeTheme_shouldHaveTheColourOfTheSchool() {
        let schoolColor = UIColor(red: 0.1, green: 0.4, blue: 0.4, alpha: 1)
        let testee = Brand.beforeTheme(schoolColor: schoolColor)

        XCTAssertEqual(testee.primary.hexString(for: .light), schoolColor.hexString(for: .light))
        XCTAssertEqual(testee.linkColor.hexString(for: .light), schoolColor.hexString(for: .light))
        XCTAssertEqual(testee.buttonPrimaryBackground.hexString(for: .light), schoolColor.hexString(for: .light))
        // Dark mode has a lighter tone of the same colour.
        let ground = UIColor.backgroundLightest.variantForDarkMode
        XCTAssertGreaterThanOrEqual(testee.primary.variantForDarkMode.contrast(against: ground), 4.5)
    }

    // MARK: - Private helpers

    private func makeImage(width: CGFloat, height: CGFloat) -> UIImage {
        // A picture from the server has one pixel for each point, whatever the screen has.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in }
    }
}
