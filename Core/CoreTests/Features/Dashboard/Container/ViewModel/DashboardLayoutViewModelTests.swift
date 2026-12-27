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

import XCTest
@testable import Core

class DashboardLayoutViewModelTests: CoreTestCase {

    /// The width without the margins of the page, and what must come out.
    private struct IPad {
        let width: CGFloat
        let columns: Int
        let card: CGFloat
        let picture: CGFloat
        let course: CGSize
    }

    func testGridLayoutCalculation() {
        environment.userDefaults?.isDashboardLayoutGrid = true
        let testee = DashboardLayoutViewModel(interactor: DashboardSettingsInteractorPreview())

        let smallLayout = testee.layoutInfo(for: 600, horizontalSizeClass: .compact)
        XCTAssertEqual(smallLayout.columns, 2)
        let largeLayout = testee.layoutInfo(for: 650, horizontalSizeClass: .compact)
        XCTAssertEqual(largeLayout.columns, 4)
    }

    func testListLayoutCalculation() {
        let interactor = DashboardSettingsInteractorPreview()
        interactor.layout.send(.list)
        let testee = DashboardLayoutViewModel(interactor: interactor)

        let smallLayout = testee.layoutInfo(for: 600, horizontalSizeClass: .compact)
        XCTAssertEqual(smallLayout.columns, 1)
        let largeLayout = testee.layoutInfo(for: 650, horizontalSizeClass: .compact)
        XCTAssertEqual(largeLayout.columns, 1)
    }

    func testMinHeight() {
        let interactor = DashboardSettingsInteractorPreview()
        let testee = DashboardLayoutViewModel(interactor: interactor)

        interactor.layout.send(.grid)
        var layout = testee.layoutInfo(for: 0, horizontalSizeClass: .compact)
        XCTAssertEqual(layout.cardMinHeight, 160)

        interactor.layout.send(.list)
        layout = testee.layoutInfo(for: 0, horizontalSizeClass: .regular)
        XCTAssertEqual(layout.cardMinHeight, 100)
    }

    func testIsWideLayout() {
        let interactor = DashboardSettingsInteractorPreview()
        let testee = DashboardLayoutViewModel(interactor: interactor)

        interactor.layout.send(.grid)
        var layout = testee.layoutInfo(for: 0, horizontalSizeClass: .regular)
        XCTAssertFalse(layout.isWideLayout)

        interactor.layout.send(.list)
        layout = testee.layoutInfo(for: 0, horizontalSizeClass: .regular)
        XCTAssertTrue(layout.isWideLayout)
    }

    // MARK: - Classes

    func test_layout_whenThereAreHomeroomsOnAnIPad_shouldFillTheWindow() {
        let testee = DashboardLayoutViewModel(interactor: DashboardSettingsInteractorPreview())
        let iPads = [
            IPad(width: 1148, columns: 3, card: 372, picture: 159, course: CGSize(width: 108, height: 56)),
            IPad(width: 788, columns: 2, card: 386, picture: 165, course: CGSize(width: 112, height: 58)),
            IPad(width: 1334, columns: 4, card: 321.5, picture: 138, course: CGSize(width: 91, height: 47)),
            IPad(width: 992, columns: 3, card: 320, picture: 137, course: CGSize(width: 90, height: 47))
        ]

        for iPad in iPads {
            let layout = testee.layoutInfo(for: iPad.width, horizontalSizeClass: .regular, hasHomerooms: true)
            XCTAssertEqual(layout.columns, iPad.columns, "\(iPad.width)")
            XCTAssertEqual(layout.cardWidth, iPad.card, accuracy: 0.01, "\(iPad.width)")
            XCTAssertEqual(layout.homeroomCard.width, layout.cardWidth, "\(iPad.width)")
            XCTAssertEqual(layout.homeroomCard.isWide, true, "\(iPad.width)")
            XCTAssertEqual(layout.homeroomCard.pictureHeight, iPad.picture, "\(iPad.width)")
            XCTAssertEqual(layout.homeroomCard.coursePicture(courseCount: 3), iPad.course, "\(iPad.width)")
        }
    }

    func test_layout_whenThereAreHomeroomsInANarrowWindow_shouldStayAsOnAPhone() {
        let interactor = DashboardSettingsInteractorPreview()
        interactor.layout.send(.list)
        let testee = DashboardLayoutViewModel(interactor: interactor)

        for width in [343, 398, 634] as [CGFloat] {
            let layout = testee.layoutInfo(for: width, horizontalSizeClass: .compact, hasHomerooms: true)
            XCTAssertEqual(layout.columns, 1, "\(width)")
            XCTAssertEqual(layout.homeroomCard, HomeroomCardLayout(width: width, isWide: false), "\(width)")
            XCTAssertEqual(layout.cardMinHeight, 160, "\(width)")
        }
    }

    func test_columns_whenTheTextIsVeryLarge_shouldBeTwoAtMost() {
        let testee = DashboardLayoutViewModel(interactor: DashboardSettingsInteractorPreview())

        let layout = testee.layoutInfo(for: 1334, horizontalSizeClass: .regular, hasHomerooms: true, isTextVeryLarge: true)

        XCTAssertEqual(layout.columns, 2)
        XCTAssertEqual(layout.cardWidth, 659)
    }

    func test_columns_whenThereAreHomerooms_shouldBeTwoOnWideScreens() {
        let interactor = DashboardSettingsInteractorPreview()
        let testee = DashboardLayoutViewModel(interactor: interactor)

        interactor.layout.send(.grid)
        XCTAssertEqual(testee.layoutInfo(for: 650, horizontalSizeClass: .regular, hasHomerooms: true).columns, 2)

        interactor.layout.send(.list)
        XCTAssertEqual(testee.layoutInfo(for: 650, horizontalSizeClass: .regular, hasHomerooms: true).columns, 2)
        XCTAssertEqual(testee.layoutInfo(for: 600, horizontalSizeClass: .compact, hasHomerooms: true).columns, 1)
    }
}
