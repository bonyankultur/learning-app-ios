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

final class MessageDraftStoreTests: CoreTestCase {

    private static let testData = (
        date1: Date.make(year: 2025, month: 9, day: 15),
        date2: Date.make(year: 2025, month: 9, day: 16),
        text: "some text"
    )
    private lazy var testData = Self.testData

    private var testee: MessageDraftStore!
    private let otherAccount = LoginSession.make(userID: "some other id")
    private var root: URL { workingDirectory.appendingPathComponent("MessageDraftStoreTests", isDirectory: true) }

    override func setUp() {
        super.setUp()
        testee = .init(place: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        testee = nil
        super.tearDown()
    }

    // MARK: - Save and read

    func test_drafts_shouldBeThoseOfThisAccountWithTheNewestFirst() throws {
        try save(id: "1", changedAt: testData.date1)
        try save(id: "2", changedAt: testData.date2)
        try save(id: "3", session: otherAccount)

        XCTAssertEqual(testee.drafts(of: currentSession).map(\.id), ["2", "1"])
        XCTAssertEqual(testee.drafts(of: currentSession).last?.content.text, testData.text)
        XCTAssertEqual(testee.drafts(of: otherAccount).map(\.id), ["3"])
    }

    func test_drafts_whenAPageHasOneOpen_shouldNotHaveIt() throws {
        try save(id: "1")

        testee.setOpen(true, "1")
        XCTAssertEqual(testee.drafts(of: currentSession).count, 0)

        testee.setOpen(false, "1")
        XCTAssertEqual(testee.drafts(of: currentSession).count, 1)
    }

    func test_save_shouldKeepOnlyTheCopiesThatTheDraftHas() throws {
        let copy1 = try testee.addCopy(of: makeFile("name 1.txt"), to: "1", of: currentSession)
        let copy2 = try testee.addCopy(of: makeFile("name 2.txt"), to: "1", of: currentSession)

        // WHEN
        try save(id: "1", copies: [copy1, copy2])
        // THEN the upload gets the name of the file
        XCTAssertEqual(url(copy1).lastPathComponent, "name 1.txt")
        XCTAssertEqual([copy1, copy2].map { exists(url($0)) }, [true, true])

        // WHEN
        try save(id: "1", copies: [copy2])
        // THEN
        XCTAssertEqual([copy1, copy2].map { exists(url($0)) }, [false, true])
    }

    func test_remove_shouldDeleteTheTextAndTheCopies() throws {
        let copy = try testee.addCopy(of: makeFile("name 1.txt"), to: "1", of: currentSession)
        try save(id: "1", copies: [copy])
        try save(id: "2")

        testee.remove("1", of: currentSession)

        XCTAssertEqual(testee.drafts(of: currentSession).map(\.id), ["2"])
        XCTAssertEqual(exists(url(copy)), false)
    }

    // MARK: - Unfinished

    func test_removeUnfinished_shouldDeleteOnlyWhatHasNoText() throws {
        let unfinished = try testee.addCopy(of: makeFile("name 1.txt"), to: "1", of: currentSession)
        let finished = try testee.addCopy(of: makeFile("name 2.txt"), to: "2", of: currentSession)
        try save(id: "2", copies: [finished])
        // The text is there, but it cannot be read
        let unreadable = root.appendingPathComponent("Drafts/\(currentSession.uniqueID)/3/draft.json")
        try FileManager.default.createDirectory(at: unreadable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: unreadable)

        // WHEN a page has not finished its first save
        testee.setOpen(true, "1")
        testee.removeUnfinished(of: currentSession)
        // THEN
        XCTAssertEqual(exists(url(unfinished)), true)

        // WHEN
        testee.setOpen(false, "1")
        testee.removeUnfinished(of: currentSession)
        // THEN
        XCTAssertEqual(exists(url(unfinished)), false)
        XCTAssertEqual(exists(url(finished, in: "2")), true)
        XCTAssertEqual(exists(unreadable), true)
    }

    // MARK: - Logout

    func test_unsentWork_shouldBeThatOfThisAccount() throws {
        XCTAssertEqual(testee.hasUnsentWork(of: currentSession), false)

        try save(id: "1")
        try save(id: "2", session: otherAccount)
        XCTAssertEqual(testee.hasUnsentWork(of: currentSession), true)

        testee.removeUnsentWork(of: currentSession)
        XCTAssertEqual(testee.hasUnsentWork(of: currentSession), false)
        XCTAssertEqual(testee.hasUnsentWork(of: otherAccount), true)
    }

    func test_unsentWork_ofAChildView_shouldEndWithTheLoginOfTheParent() throws {
        let person = currentSession.baseURL.appendingPathComponent("users").appendingPathComponent(currentSession.userID)
        let childView = LoginSession.make(baseURL: currentSession.baseURL, masquerader: person, userID: "some child id")
        try save(id: "1", session: childView)

        XCTAssertEqual(testee.drafts(of: currentSession).count, 0)
        XCTAssertEqual(testee.hasUnsentWork(of: currentSession), true)
        XCTAssertEqual(testee.hasUnsentWork(of: otherAccount), false)

        testee.removeUnsentWork(of: currentSession)
        XCTAssertEqual(testee.hasUnsentWork(of: childView), false)
    }

    // MARK: - Text of the row

    func test_ownText_shouldNotHaveTheSignature() {
        var draft = makeDraft(id: "1")
        XCTAssertEqual(draft.ownText, testData.text)

        draft.signature = "---\nsome signature"
        draft.content.text += "\n\n---\nsome signature"
        XCTAssertEqual(draft.ownText, testData.text)
    }

    // MARK: - Private helpers

    private func save(
        id: String,
        session: LoginSession? = nil,
        changedAt: Date = MessageDraftStoreTests.testData.date1,
        copies: [String] = []
    ) throws {
        let session: LoginSession = session ?? currentSession
        try testee.save(makeDraft(id: id, session: session, changedAt: changedAt, copies: copies), of: session)
    }

    private func makeDraft(
        id: String,
        session: LoginSession? = nil,
        changedAt: Date = MessageDraftStoreTests.testData.date1,
        copies: [String] = []
    ) -> MessageDraft {
        .make(
            id: id,
            session: session ?? currentSession,
            changedAt: changedAt,
            content: .init(text: testData.text),
            attachments: copies.map {
                .init(name: "some name", size: 42, mimeClass: nil, contentType: nil, copy: $0, isFromCanvas: false)
            }
        )
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = root.appendingPathComponent("source", isDirectory: true).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("some data".utf8).write(to: url)
        return url
    }

    private func url(_ copy: String, in id: String = "1") -> URL {
        testee.url(ofCopy: copy, in: id, of: currentSession)
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}
