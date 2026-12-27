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
@testable import Teacher
import TestsFoundation
import XCTest

final class SpeedGraderTabPickerTests: TeacherTestCase {

    private static let testData = (
        tabs: [
            SpeedGraderTabPicker.Tab(title: "some rather long title", shortTitle: "title 1"),
            SpeedGraderTabPicker.Tab(title: "title 2", shortTitle: "title 2")
        ],
        fontSize: CGFloat(20)
    )
    private lazy var testData = Self.testData

    // MARK: - Words

    func test_words_whenThereIsRoom_shouldBeWholeAndNotSmaller() {
        let testee = makeWords(width: 1000)

        XCTAssertEqual(testee.titles, ["some rather long title", "title 2"])
        XCTAssertEqual(testee.fontSize, testData.fontSize)
    }

    func test_words_shouldGetSmallerBeforeTheShortOnesTakeTheirPlace() {
        let widths = stride(from: CGFloat(600), through: 200, by: -10)
        let words = widths.map { makeWords(width: $0) }

        XCTAssertEqual(words.contains { $0.titles.first == "some rather long title" && $0.fontSize < testData.fontSize }, true)
        XCTAssertEqual(words.last?.titles, ["title 1", "title 2"])
        XCTAssertEqual(words.allSatisfy { $0.fontSize >= testData.fontSize * 0.7 }, true)
    }

    // MARK: - Size

    func test_height_shouldGrowWithTheTextOnlyToTheLimit() {
        XCTAssertEqual(SpeedGraderTabPicker.height(for: .large), 32)
        XCTAssertGreaterThan(SpeedGraderTabPicker.height(for: .accessibility1), 32)
        XCTAssertEqual(SpeedGraderTabPicker.height(for: .accessibility5), SpeedGraderTabPicker.height(for: .accessibility1))
    }

    // MARK: - Private helpers

    private func makeWords(width: CGFloat) -> SpeedGraderTabPicker.Words {
        .init(tabs: testData.tabs, fontSize: testData.fontSize, width: width)
    }
}
