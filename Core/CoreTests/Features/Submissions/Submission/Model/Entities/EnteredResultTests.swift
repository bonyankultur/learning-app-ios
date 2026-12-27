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
import TestsFoundation
import XCTest

final class EnteredResultTests: CoreTestCase {

    // MARK: - Equal

    func test_equal_shouldCompareTheResultBeforeTheLatePenalty() {
        let result = EnteredResult(.make(entered_grade: "7", entered_score: 7, grade: "5", score: 5))

        XCTAssertEqual(result, EnteredResult(.make(entered_grade: "7", entered_score: 7, grade: "7", score: 7)))
        XCTAssertNotEqual(result, EnteredResult(.make(entered_grade: "3", entered_score: 3, grade: "5", score: 5)))
    }

    func test_equal_whenExcused_shouldNotLookAtThePoints() {
        let result = EnteredResult(.make(entered_score: 7, excused: true))

        XCTAssertEqual(result, EnteredResult(.make(excused: true)))
        XCTAssertNotEqual(result, EnteredResult(.make(entered_score: 7, excused: false)))
    }

    // MARK: - To send

    func test_gradeToSend_shouldBeTheExactPoints() {
        XCTAssertEqual(gradeToSend(grade: "2.33", score: 2.333, type: .points), "2.333")
        XCTAssertEqual(gradeToSend(grade: "83.33%", score: 8.333, type: .percent), "8.333")
        XCTAssertEqual(gradeToSend(grade: "B+", score: 8.7, type: .letter_grade), "8.7")
        XCTAssertEqual(gradeToSend(grade: "3.5", score: 8.7, type: .gpa_scale), "3.5")
    }

    func test_gradeToSend_whenPointsSayNothing_shouldBeTheGrade() {
        XCTAssertEqual(gradeToSend(grade: "complete", score: 10, type: .pass_fail), "complete")
        XCTAssertEqual(gradeToSend(grade: "B+", score: 0, type: .letter_grade, pointsPossible: 0), "B+")
        XCTAssertEqual(gradeToSend(grade: "70%", score: 0, type: .percent, pointsPossible: nil), "70%")
    }

    func test_gradeToSend_whenThereIsNoResult_shouldRemoveIt() {
        XCTAssertEqual(gradeToSend(grade: nil, score: nil, type: .points), "")
        XCTAssertEqual(gradeToSend(grade: "", score: nil, type: .letter_grade), "")
    }

    // MARK: - Private helpers

    private func gradeToSend(grade: String?, score: Double?, type: GradingType, pointsPossible: Double? = 10) -> String {
        EnteredResult(.make(entered_grade: grade, entered_score: score)).gradeToSend(gradingType: type, pointsPossible: pointsPossible)
    }
}
