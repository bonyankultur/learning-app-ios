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
import SwiftUI
import XCTest

final class HomeroomCardLayoutTests: XCTestCase {

    // MARK: - Narrow

    func test_sizes_whenNarrow_shouldBeThoseOfAPhone() {
        // WHEN the phone is small
        var testee = HomeroomCardLayout(width: 343, isWide: false)
        // THEN
        XCTAssertEqual(testee.pictureHeight, 92)
        XCTAssertEqual(testee.coursePicture(courseCount: 1), CGSize(width: 108, height: 56))
        XCTAssertEqual(testee.coursePicture(courseCount: 3), CGSize(width: 98, height: 56))
        XCTAssertEqual(testee.coursePicture(courseCount: 4), CGSize(width: 108, height: 56))

        // WHEN the phone is large
        testee = HomeroomCardLayout(width: 398, isWide: false)
        // THEN
        XCTAssertEqual(testee.pictureHeight, 92)
        XCTAssertEqual(testee.coursePicture(courseCount: 3), CGSize(width: 108, height: 56))
    }

    // MARK: - Wide

    func test_coursePicture_whenWide_shouldNotBeStretchedForFewCourses() {
        let testee = HomeroomCardLayout(width: 386, isWide: true)

        for count in 1...3 {
            XCTAssertEqual(testee.coursePicture(courseCount: count), CGSize(width: 112, height: 58), "\(count)")
        }
    }

    func test_coursePicture_whenWideWithMoreThanThreeCourses_shouldScrollAsBefore() {
        let testee = HomeroomCardLayout(width: 320, isWide: true)

        XCTAssertEqual(testee.coursePicture(courseCount: 4), CGSize(width: 108, height: 56))
    }

    // MARK: - Text size

    func test_hasCourseRows_shouldBeginWithTheFirstSizeForAccessibility() {
        XCTAssertEqual(HomeroomCardLayout.hasCourseRows(at: .large), false)
        XCTAssertEqual(HomeroomCardLayout.hasCourseRows(at: .xxxLarge), false)

        XCTAssertEqual(HomeroomCardLayout.hasCourseRows(at: .accessibility1), true)
        XCTAssertEqual(HomeroomCardLayout.hasCourseRows(at: .accessibility5), true)
    }
}
