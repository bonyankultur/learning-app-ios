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

final class TextDraftStoreTests: CoreTestCase {

    private static let testData = (
        handIn: TextDraftStore.Place(kind: .handIn, assignmentID: "1", userID: "7"),
        comment: TextDraftStore.Place(kind: .comment, assignmentID: "1", userID: "7"),
        otherAssignment: TextDraftStore.Place(kind: .handIn, assignmentID: "2", userID: "7"),
        text: "some text",
        otherText: "some other text"
    )
    private lazy var testData = Self.testData

    private var testee: TextDraftStore!
    private let otherAccount = LoginSession.make(userID: "some other id")
    private var root: URL { workingDirectory.appendingPathComponent("TextDraftStoreTests", isDirectory: true) }

    override func setUp() {
        super.setUp()
        testee = .init(folder: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        testee = nil
        super.tearDown()
    }

    func test_text_shouldBelongToOnePlaceOfOneAccount() {
        XCTAssertEqual(testee.text(at: testData.handIn, of: currentSession), nil)

        XCTAssertEqual(testee.save(testData.text, at: testData.handIn, of: currentSession), true)

        XCTAssertEqual(testee.text(at: testData.handIn, of: currentSession), testData.text)
        XCTAssertEqual(testee.text(at: testData.comment, of: currentSession), nil)
        XCTAssertEqual(testee.text(at: testData.otherAssignment, of: currentSession), nil)
        XCTAssertEqual(testee.text(at: testData.handIn, of: otherAccount), nil)

        // WHEN the text changes
        testee.save(testData.otherText, at: testData.handIn, of: currentSession)
        // THEN
        XCTAssertEqual(testee.text(at: testData.handIn, of: currentSession), testData.otherText)

        // WHEN
        testee.remove(at: testData.handIn, of: currentSession)
        // THEN
        XCTAssertEqual(testee.text(at: testData.handIn, of: currentSession), nil)
    }

    func test_save_whenPhoneCannotSave_shouldSayIt() throws {
        // A file stands where the folder must be
        try "some text".write(to: root, atomically: true, encoding: .utf8)

        XCTAssertEqual(testee.save(testData.text, at: testData.handIn, of: currentSession), false)
    }

    // MARK: - Logout

    func test_logout_shouldDeleteOnlyTheTextsOfThisPersonAndOfTheirChildren() {
        let childView = currentSession.childView(of: .make(id: "42"))
        testee.save(testData.text, at: testData.handIn, of: currentSession)
        testee.save(testData.text, at: testData.handIn, of: childView)
        testee.save(testData.text, at: testData.handIn, of: otherAccount)
        XCTAssertEqual(testee.hasUnsentWork(of: currentSession), true)

        testee.removeUnsentWork(of: currentSession)

        XCTAssertEqual(testee.hasUnsentWork(of: currentSession), false)
        XCTAssertEqual(testee.text(at: testData.handIn, of: childView), nil)
        XCTAssertEqual(testee.text(at: testData.handIn, of: otherAccount), testData.text)
    }
}
