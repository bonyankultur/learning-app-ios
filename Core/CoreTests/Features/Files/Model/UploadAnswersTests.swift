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

final class UploadAnswersTests: XCTestCase {

    private static let testData = (
        piece1: Data("some ".utf8),
        piece2: Data("answer".utf8),
        answer: Data("some answer".utf8)
    )
    private lazy var testData = Self.testData

    private var folder: URL!

    override func setUp() {
        super.setUp()
        folder = URL.Directories.temporary.appendingPathComponent("UploadAnswersTests", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        folder = nil
        super.tearDown()
    }

    func test_take_whenAnswerComesInTwoPieces_shouldPutThemTogetherAndForgetThem() {
        let testee = UploadAnswers(folder: folder)
        testee.add(testData.piece1, taskID: "1")
        testee.add(Data("other".utf8), taskID: "2")
        testee.add(testData.piece2, taskID: "1")

        XCTAssertEqual(testee.take(taskID: "1"), [testData.answer])
        XCTAssertEqual(testee.take(taskID: "1"), [])
        XCTAssertEqual(testee.take(taskID: "2"), [Data("other".utf8)])
        XCTAssertEqual(testee.take(taskID: nil), [])
    }

    func test_take_whenAppStartsAgainBetweenTwoPieces_shouldAlsoHaveTheWholeAnswer() {
        UploadAnswers(folder: folder).add(testData.piece1, taskID: "1")

        // WHEN
        let testee = UploadAnswers(folder: folder)
        testee.add(testData.piece2, taskID: "1")

        // THEN
        XCTAssertEqual(testee.take(taskID: "1").last, testData.answer)
        XCTAssertEqual(UploadAnswers(folder: folder).take(taskID: "1"), [])
    }

    func test_take_whenSystemBringsTheFirstPieceAgain_shouldHaveTheWholeAnswerFirst() {
        UploadAnswers(folder: folder).add(testData.piece1, taskID: "1")

        let testee = UploadAnswers(folder: folder)
        testee.add(testData.piece1, taskID: "1")
        testee.add(testData.piece2, taskID: "1")

        XCTAssertEqual(testee.take(taskID: "1").first, testData.answer)
    }
}
