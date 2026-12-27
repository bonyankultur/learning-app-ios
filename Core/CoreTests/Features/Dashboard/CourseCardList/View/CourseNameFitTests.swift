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
import XCTest

final class CourseNameFitTests: XCTestCase {

    private static let testData = (
        word: "someword",
        name: "someword aa"
    )
    private lazy var testData = Self.testData

    func test_fit_whenEachWordFits_shouldKeepTheSizes() {
        let testee = makeFit(roomInWidthsOfTheWord: 1.1)

        XCTAssertEqual(testee.scale, 1)
        XCTAssertEqual(testee.width, pictureWidth(1.1))
    }

    func test_fit_whenWordIsALittleTooWide_shouldMakeTheLettersSmaller() {
        let testee = makeFit(roomInWidthsOfTheWord: 0.9)

        XCTAssertEqual(testee.scale, 0.9, accuracy: 0.001)
        XCTAssertEqual(testee.width, pictureWidth(0.9), accuracy: 1)
    }

    func test_fit_whenWordIsMuchTooWide_shouldStopAt80PercentAndMakeThePlaceWider() {
        let testee = makeFit(roomInWidthsOfTheWord: 0.5)

        XCTAssertEqual(testee.scale, 0.8)
        XCTAssertGreaterThan(testee.width, wordWidth * 0.8)
    }

    func test_fit_whenThereIsNoName() {
        let testee = CourseNameFit(name: "", font: font, pictureWidth: 100)

        XCTAssertEqual(testee.scale, 1)
        XCTAssertEqual(testee.width, 100)
    }

    // MARK: - Width of the pictures

    func test_pictureWidth() {
        // WHEN three courses are on the card of the smallest phone
        let width = CourseTile.pictureWidth(courseCount: 3, cardWidth: 343)
        // THEN all of them and the margins fit
        XCTAssertEqual(width, 98)
        XCTAssertLessThanOrEqual(3 * width + 2 * CourseTile.spacing + 2 * CourseTile.margin, 343)

        // WHEN there is room, or the row scrolls in any case
        for (count, cardWidth) in [(3, 398), (2, 343), (4, 343), (0, 343)] as [(Int, CGFloat)] {
            // THEN
            XCTAssertEqual(CourseTile.pictureWidth(courseCount: count, cardWidth: cardWidth), 108, "\(count)")
        }
    }

    // MARK: - Private helpers

    private let font = UIFont.systemFont(ofSize: 40)
    private var wordWidth: CGFloat { testData.word.size(withAttributes: [.font: font]).width }

    private func pictureWidth(_ widthsOfTheWord: CGFloat) -> CGFloat {
        wordWidth * widthsOfTheWord + 1
    }

    private func makeFit(roomInWidthsOfTheWord widths: CGFloat) -> CourseNameFit {
        CourseNameFit(name: testData.name, font: font, pictureWidth: pictureWidth(widths))
    }
}
