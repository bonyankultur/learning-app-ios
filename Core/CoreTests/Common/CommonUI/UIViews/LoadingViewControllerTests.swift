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
import UIKit
import XCTest

final class LoadingViewControllerTests: CoreTestCase {

    // MARK: - Size of the symbol

    func test_symbolSide_shouldBeAThirdOfTheShortSideAnd200AtMost() {
        for (width, height, side) in [(402, 874, 134), (375, 667, 125), (820, 1180, 200), (320, 1180, 107)] as [(CGFloat, CGFloat, CGFloat)] {
            XCTAssertEqual(LoadingViewController.symbolSide(in: CGSize(width: width, height: height)), side, "\(width)")
            // After a turn
            XCTAssertEqual(LoadingViewController.symbolSide(in: CGSize(width: height, height: width)), side, "\(width)")
        }
    }

    func test_layout_whenTheWindowGetsItsSize_shouldHaveTheRightSymbolAtOnce() throws {
        let testee = LoadingViewController.create()
        testee.loadViewIfNeeded()
        let symbol = try XCTUnwrap(testee.view.subviews.first { $0 is UIImageView })

        for (width, side) in [(402, 134), (820, 200)] as [(CGFloat, CGFloat)] {
            testee.view.frame = CGRect(x: 0, y: 0, width: width, height: 1000)
            testee.view.layoutIfNeeded()

            XCTAssertEqual(symbol.frame, CGRect(x: (width - side) / 2, y: (1000 - side) / 2, width: side, height: side), "\(width)")
        }
    }
}
