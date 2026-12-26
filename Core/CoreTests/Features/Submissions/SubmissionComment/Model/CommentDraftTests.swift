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

final class CommentDraftTests: CoreTestCase {

    private static let text = "some text"

    private var testee: CommentDraft!
    private var root: URL { workingDirectory.appendingPathComponent("CommentDraftTests", isDirectory: true) }

    override func setUp() {
        super.setUp()
        testee = makeDraft(userID: "7")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        testee = nil
        super.tearDown()
    }

    func test_keep_shouldSaveTheTextForOneStudent() {
        testee.keep(Self.text)

        XCTAssertEqual(makeDraft(userID: "7")?.text, Self.text)
        XCTAssertEqual(makeDraft(userID: "8")?.text, nil)

        // WHEN the person takes the text away
        testee.keep(" \n")
        // THEN
        XCTAssertEqual(testee.text, nil)
    }

    func test_didArrive_shouldDeleteOnlyTheCommentThatHasArrived() {
        testee.keep(" \(Self.text)\n")
        testee.didArrive(Self.text)
        XCTAssertEqual(testee.text, nil)

        // WHEN the person has typed the next one since
        testee.keep("some other text")
        testee.didArrive(Self.text)
        // THEN
        XCTAssertEqual(testee.text, "some other text")
    }

    func test_didNotArrive_shouldKeepItWithTheNextComment() {
        // WHEN nothing is typed since
        testee.keep(Self.text)
        testee.didNotArrive(Self.text)
        XCTAssertEqual(testee.text, Self.text)

        // WHEN the person has typed the next one since
        testee.keep("some other text")
        testee.didNotArrive(Self.text)
        XCTAssertEqual(testee.text, "some text\n\nsome other text")

        // WHEN the person has taken the next one away
        testee.keep("")
        testee.didNotArrive(Self.text)
        XCTAssertEqual(testee.text, Self.text)
    }

    func test_keep_whenPersonHasLoggedOut_shouldSaveNothing() {
        environment.userDidLogout(session: currentSession)
        LoginSession.remove(currentSession)

        testee.keep(Self.text)

        XCTAssertEqual(testee.text, nil)
    }

    // MARK: - Private helpers

    private func makeDraft(userID: String) -> CommentDraft? {
        let folder = UnsentWorkFolder(root: root, oldDatabaseFolder: root, oldUploads: root)
        return CommentDraft(assignmentID: "1", userID: userID, env: environment, store: TextDraftStore(folder: folder))
    }
}
