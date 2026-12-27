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

import Foundation
@testable import Teacher
import XCTest

final class AttendanceScreenTests: XCTestCase {

    private static let testData = (
        shortTitle: CGFloat(150),
        longTitle: CGFloat(260)
    )
    private lazy var testData = Self.testData

    func test_isTitleInBar_onAPhone() {
        XCTAssertEqual(isTitleInBar(testData.shortTitle, pageWidth: 375), true)
        XCTAssertEqual(isTitleInBar(testData.shortTitle, pageWidth: 440), true)
        XCTAssertEqual(isTitleInBar(testData.longTitle, pageWidth: 402), false)

        // WHEN there is one button less
        XCTAssertEqual(isTitleInBar(200, pageWidth: 375), false)
        XCTAssertEqual(isTitleInBar(200, pageWidth: 375, buttonCount: 1), true)
    }

    func test_isTitleInBar_onAPad() {
        // WHEN it is the narrow left column, or a narrow window
        XCTAssertEqual(isTitleInBar(testData.shortTitle, pageWidth: 320, isPad: true), false)
        XCTAssertEqual(isTitleInBar(testData.shortTitle, pageWidth: 375, isPad: true), false)

        // WHEN it is the large right part
        XCTAssertEqual(isTitleInBar(testData.shortTitle, pageWidth: 860, isPad: true), true)
        XCTAssertEqual(isTitleInBar(testData.longTitle, pageWidth: 860, isPad: true), true)
    }

    // MARK: - Private helpers

    private func isTitleInBar(_ titleWidth: CGFloat, pageWidth: CGFloat, buttonCount: Int = 2, isPad: Bool = false) -> Bool {
        AttendanceScreen.isTitleInBar(titleWidth: titleWidth, pageWidth: pageWidth, buttonCount: buttonCount, isPad: isPad)
    }
}
