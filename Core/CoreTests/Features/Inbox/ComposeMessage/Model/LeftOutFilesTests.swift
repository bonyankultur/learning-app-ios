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

final class LeftOutFilesTests: CoreTestCase {

    private static let testData = (
        draftID: "some draft",
        subject: "some subject",
        name1: "name 1.txt",
        name2: "name 2.txt"
    )
    private lazy var testData = Self.testData

    private var store: MessageDraftStore!
    private var root: URL { workingDirectory.appendingPathComponent("LeftOutFilesTests", isDirectory: true) }
    private var draft: MessageDraft? { store.drafts(of: currentSession).first }

    override func setUp() {
        super.setUp()
        store = .init(place: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        store = nil
        super.tearDown()
    }

    func test_keep_whenAllFilesHaveArrived_shouldKeepNothing() throws {
        let testee = try makeTestee()

        // WHEN
        testee.keep(after: makeAnswer(fileIDs: ["41", "42"]), to: makeParameters())
        // THEN
        XCTAssertNil(draft)

        // WHEN the server writes one ID in another way
        testee.keep(after: makeAnswer(fileIDs: ["41", "10000000000042"]), to: makeParameters())
        // THEN
        XCTAssertNil(draft)
    }

    func test_keep_whenTheAnswerDoesNotNameTheFiles_shouldKeepNothing() throws {
        let testee = try makeTestee()

        testee.keep(after: makeAnswer(fileIDs: nil), to: makeParameters())

        XCTAssertNil(draft)
    }

    func test_keep_whenAFileIsMissing_shouldAnswerTheNewMessageWithIt() throws {
        try makeTestee().keep(after: makeAnswer(fileIDs: ["41"]), to: makeParameters())

        XCTAssertEqual(draft?.hasOnlyLeftOutFiles, true)
        XCTAssertEqual(draft?.kind, .reply)
        XCTAssertEqual(draft?.conversationID, "7")
        XCTAssertEqual(draft?.messageID, "8")
        XCTAssertEqual(draft?.content.subject, testData.subject)
        XCTAssertEqual(draft?.content.text, "")
        // Not the person who has sent it
        XCTAssertEqual(draft?.content.recipients.flatMap(\.ids), ["2", "3"])

        XCTAssertEqual(draft?.attachments.map(\.name), [testData.name2])
        // It goes out as a new file
        XCTAssertNil(draft?.attachments.first?.id)
        XCTAssertEqual(draft?.attachments.first?.isFromCanvas, false)
    }

    func test_keep_shouldHaveACopyOfItsOwn() throws {
        try makeTestee().keep(after: makeAnswer(fileIDs: ["41"]), to: makeParameters())
        store.remove(testData.draftID, of: currentSession)

        let id = try XCTUnwrap(draft?.id)
        let copy = try XCTUnwrap(draft?.attachments.first?.copy)
        XCTAssertEqual(try String(contentsOf: store.url(ofCopy: copy, in: id, of: currentSession), encoding: .utf8), testData.name2)
    }

    func test_keep_whenThereIsNoCopy_shouldTakeTheFileFromCanvas() throws {
        try makeTestee(hasCopies: false).keep(after: makeAnswer(fileIDs: []), to: makeParameters())

        XCTAssertEqual(draft?.attachments.map(\.id), ["41", "42"])
        XCTAssertEqual(draft?.attachments.map(\.isFromCanvas), [true, true])
        XCTAssertEqual(draft?.attachments.map(\.needsCopy), [true, true])
    }

    func test_keep_whenTheAnswerDoesNotNameTheReceivers_shouldUseThoseOfTheSend() throws {
        // The person 4 is in the conversation, and did not get the message
        try makeTestee().keep(after: makeAnswer(fileIDs: ["41"], hasReceivers: false), to: makeParameters())

        XCTAssertEqual(draft?.content.recipients.flatMap(\.ids), ["2", "3"])
    }

    // MARK: - Line after the send

    func test_leftOutCount() throws {
        let count = { self.store.leftOutCount(ofDraft: $0, of: self.currentSession) }
        XCTAssertEqual(count(testData.draftID), 0)

        // WHEN one file is missing, also in the conversation of a second family
        try makeTestee().keep(after: makeAnswer(fileIDs: ["41"]), to: makeParameters())
        try makeTestee().keep(after: makeAnswer(fileIDs: ["41"]), to: makeParameters())
        // THEN
        XCTAssertEqual(count(testData.draftID), 1)
        XCTAssertEqual(count("other draft"), 0)

        // WHEN two are
        try makeTestee().keep(after: makeAnswer(fileIDs: []), to: makeParameters())
        // THEN
        XCTAssertEqual(count(testData.draftID), 2)
    }

    func test_showSent_shouldSayThatFilesAreMissing() {
        for (count, text) in [
            (0, "some text"),
            (1, "The message was sent, but one file is missing"),
            (2, "The message was sent, but 2 files are missing")
        ] {
            let snackBar = SnackBarViewModel()
            snackBar.showSent("some text", leftOutCount: count)
            XCTAssertEqual(snackBar.visibleSnack, text)
        }
    }

    // MARK: - Private helpers

    private func makeTestee(hasCopies: Bool = true) throws -> LeftOutFiles {
        let attachments = try [("41", testData.name1), ("42", testData.name2)].map { id, name in
            let copy = hasCopies ? try store.addCopy(of: makeFile(name), to: testData.draftID, of: currentSession) : nil
            return MessageDraft.Attachment(name: name, size: 7, mimeClass: nil, contentType: nil, copy: copy, id: id, isFromCanvas: false)
        }
        return LeftOutFiles(draftID: testData.draftID, attachments: attachments, owner: currentSession, store: store)
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(name.utf8).write(to: url)
        return url
    }

    private func makeParameters() -> MessageParameters {
        .init(subject: testData.subject, body: "some text", recipientIDs: ["2", "3"], attachmentIDs: ["41", "42"], bulkMessage: false)
    }

    private func makeAnswer(fileIDs: [String]?, hasReceivers: Bool = true) -> APIConversation {
        let me = currentSession.userID
        return .make(
            id: "7",
            participants: [me, "2", "3", "4"].map { .make(id: $0) },
            audience: ["2", "3", "4"],
            messages: [.make(
                id: "8",
                author_id: me,
                attachments: fileIDs?.map { .make(id: ID($0)) },
                participating_user_ids: hasReceivers ? [ID(me), "2", "3"] : nil
            )]
        )
    }
}
