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
import Foundation
@testable import Teacher
import TestsFoundation
import XCTest

final class GradeInputTextTests: TeacherTestCase {

    private static let testData = (
        swedish: Locale(identifier: "sv_SE"),
        roundedText: "2,33",
        otherText: "7"
    )
    private lazy var testData = Self.testData

    private var testee: GradeInputText!

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    // MARK: - Nothing changed

    func test_end_whenNothingWasTyped_shouldSendNothing() {
        // WHEN the server has 2.333
        testee = makeTestee(testData.roundedText)
        // THEN
        XCTAssertEqual(end(saved: testData.roundedText), nil)
        XCTAssertEqual(testee.text, testData.roundedText)

        // WHEN there is no result
        testee = makeTestee("")
        // THEN
        XCTAssertEqual(end(saved: ""), nil)

        // WHEN the field has a word
        testee = makeTestee("Excused")
        // THEN
        XCTAssertEqual(end(saved: "Excused"), nil)
    }

    func test_end_whenTheSameNumberWasTyped_shouldSendNothing() {
        testee = makeTestee("2,5")

        testee.text = "2,50"

        XCTAssertEqual(end(saved: "2,5"), nil)
        XCTAssertEqual(testee.text, "2,5")
    }

    // MARK: - Changed

    func test_end_whenTheTextWasChanged_shouldSendIt() {
        // WHEN
        testee = makeTestee(testData.roundedText)
        testee.text = "2,5"
        // THEN
        XCTAssertEqual(end(saved: testData.roundedText), "2,5")
        XCTAssertEqual(testee.text, "2,5")

        // WHEN the field was cleared
        testee = makeTestee(testData.roundedText)
        testee.text = ""
        // THEN
        XCTAssertEqual(end(saved: testData.roundedText), "")

        // WHEN it is no number, so that the page can say it
        testee = makeTestee("")
        testee.text = "2,,5"
        // THEN
        XCTAssertEqual(end(saved: ""), "2,,5")
    }

    // MARK: - New value from the server

    func test_savedTextDidChange_whenNothingWasTyped_shouldShowTheNewValueAndNotSendIt() {
        testee = makeTestee(testData.roundedText)

        testee.savedTextDidChange(to: testData.otherText)

        XCTAssertEqual(testee.text, testData.otherText)
        XCTAssertEqual(end(saved: testData.otherText), nil)
        XCTAssertEqual(testee.text, testData.otherText)
    }

    func test_savedTextDidChange_whileTheTeacherWrites_shouldKeepTheTypedText() {
        // WHEN
        testee = makeTestee(testData.roundedText)
        testee.text = "2,5"
        testee.savedTextDidChange(to: testData.otherText)
        // THEN
        XCTAssertEqual(testee.text, "2,5")
        XCTAssertEqual(end(saved: testData.otherText), "2,5")

        // WHEN the teacher types the old value again
        testee = makeTestee("5")
        testee.text = "6"
        testee.savedTextDidChange(to: testData.otherText)
        testee.text = "5"
        // THEN
        XCTAssertEqual(end(saved: testData.otherText), nil)
        XCTAssertEqual(testee.text, testData.otherText)
    }

    func test_savedTextDidChange_whenNobodyIsInTheField_shouldShowTheNewValue() {
        testee = GradeInputText(text: testData.roundedText)

        testee.savedTextDidChange(to: testData.otherText)

        XCTAssertEqual(testee.text, testData.otherText)
    }

    // MARK: - Another choice of the teacher

    func test_forget_shouldDropTheTypedTextAndNotSendIt() {
        testee = makeTestee("2")
        testee.text = "5"

        // WHEN the teacher taps "No Grade", and the server answers later
        testee.forget(saved: "2")
        XCTAssertEqual(testee.text, "2")
        testee.savedTextDidChange(to: "")

        // THEN
        XCTAssertEqual(testee.text, "")
        XCTAssertEqual(end(saved: ""), nil)
    }

    func test_end_whenTheTextIsNoNumber_shouldGiveItEachTime() {
        testee = makeTestee("2")
        testee.text = "2,,5"
        XCTAssertEqual(end(saved: "2"), "2,,5")

        testee.begin(text: testee.text, saved: "2")

        XCTAssertEqual(end(saved: "2"), "2,,5")
    }

    // MARK: - After a failed save

    func test_end_whenTheSaveBeforeFailed_shouldKeepTheTextOfTheTeacher() {
        testee = makeTestee("2")
        testee.text = "5"
        XCTAssertEqual(end(saved: "2"), "5")

        // WHEN the server still has the old value, and the teacher only taps in the field
        testee.begin(text: testee.text, saved: "2")
        // THEN
        XCTAssertEqual(end(saved: "2"), nil)
        XCTAssertEqual(testee.text, "5")
    }

    // MARK: - Private helpers

    /// The teacher is in the field.
    private func makeTestee(_ text: String) -> GradeInputText {
        var testee = GradeInputText(text: text)
        testee.begin(text: text, saved: text)
        return testee
    }

    private func end(saved: String) -> String? {
        testee.end(saved: saved, locale: testData.swedish)
    }
}
