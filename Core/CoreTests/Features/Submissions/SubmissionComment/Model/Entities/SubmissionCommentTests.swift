//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import Foundation
import XCTest
@testable import Core
import TestsFoundation

class SubmissionCommentTests: CoreTestCase {
    func testMediaType() {
        let comment = SubmissionComment.make()
        XCTAssertNil(comment.mediaType)
        comment.mediaType = .audio
        XCTAssertEqual(comment.mediaType, .audio)
        XCTAssertEqual(comment.mediaTypeRaw, "audio")
    }

    func testAttempt() {
        XCTAssertNil(SubmissionComment.make().attempt)
        XCTAssertEqual(SubmissionComment.make(from: .make(id: "submission-1-2")).attempt, 2)
    }

    func testAttachmentsSorted() {
        let submission = SubmissionComment.make(from: .make(
            attachments: [
                .make(id: "42"),
                .make(id: "1"),
                .make(id: "3")
            ]
        ))

        XCTAssertEqual(submission.attachmentsSorted.map(\.id), ["1", "3", "42"])
    }

    // MARK: - On its way

    func test_createdAtLocalizedString_whenTheServerDoesNotHaveIt_shouldSayThatItIsBeingSent() {
        let comment = SubmissionComment.make(from: .make(id: "7"))
        XCTAssertEqual(comment.isOnItsWay, false)
        XCTAssertNotEqual(comment.createdAtLocalizedString, "On its way")

        comment.id = SubmissionComment.placeholderID("some batch")
        comment.comment = "some text"
        XCTAssertEqual(comment.isOnItsWay, true)
        XCTAssertEqual(comment.createdAtLocalizedString, "On its way")
        XCTAssertEqual(comment.accessibilityLabelForHeader, "On its way, some text")
    }

    func test_namesOfFiles_shouldBeThoseOfTheCommentOnItsWay() throws {
        let manager = UploadManager.shared
        let file = File.make(batchID: "some batch", removeID: true, session: currentSession, in: manager.viewContext)
        file.localFileURL = URL(fileURLWithPath: "/some film.mp4")
        try manager.viewContext.save()
        let comment = SubmissionComment.make(from: .make(id: "7"))
        XCTAssertEqual(manager.namesOfFiles(ofCommentOnItsWay: comment), [])

        comment.id = SubmissionComment.placeholderID("some batch")
        XCTAssertEqual(manager.namesOfFiles(ofCommentOnItsWay: comment), ["some film.mp4"])
    }

    func test_answerOfTheServer_shouldKeepOnlyACommentThatIsStillSent() {
        let onItsWay = SubmissionComment.make(from: .make(id: "7"))
        let leftOver = SubmissionComment.make(from: .make(id: "8"))
        onItsWay.id = SubmissionComment.placeholderID("42")
        leftOver.id = SubmissionComment.placeholderID("some batch")
        TextCommentsInProgress.add(onItsWay.id)
        defer { TextCommentsInProgress.remove(onItsWay.id) }

        // WHEN the list asks the server
        let answer = APISubmission.make(
            assignment_id: onItsWay.assignmentID,
            submission_comments: [.make(id: "9", comment: "some other text")],
            user_id: onItsWay.userID
        )
        Submission.save(answer, in: databaseClient)
        // THEN
        XCTAssertEqual(ids, [SubmissionComment.placeholderID("42"), "9"])

        // WHEN the comment arrives, and the list has it already
        SubmissionComment.save(.make(id: "9"), for: answer, replacing: onItsWay.id, in: databaseClient)
        // THEN
        XCTAssertEqual(ids, ["9"])
    }

    func test_answerOfTheServer_whenItHasTheCommentBeforeTheApp_shouldShowItOneTime() {
        let onItsWay = SubmissionComment.make(from: .make(id: "7", author_id: "3", comment: "some text"))
        onItsWay.id = SubmissionComment.placeholderID("42")
        TextCommentsInProgress.add(onItsWay.id)
        defer { TextCommentsInProgress.remove(onItsWay.id) }

        // WHEN another person has written the same words
        save(comments: [.make(id: "8", author_id: "4", comment: "some text")], besides: onItsWay)
        // THEN
        XCTAssertEqual(ids, [SubmissionComment.placeholderID("42"), "8"])

        // WHEN
        save(comments: [.make(id: "8", author_id: "4", comment: "some text"), .make(id: "9", author_id: "3", comment: "some text")], besides: onItsWay)
        // THEN
        XCTAssertEqual(ids, ["8", "9"])
    }

    func test_answerOfTheServer_whenTwoCommentsHaveTheSameWords_shouldTakeOnlyTheOlderOne() {
        let comments = ["41", "42"].map { name in
            let comment = SubmissionComment.make(from: .make(id: name, author_id: "3", comment: "some text"))
            comment.id = SubmissionComment.placeholderID(name)
            comment.createdAt = Date.make(year: 2025, month: 9, day: 15, minute: Int(name))
            TextCommentsInProgress.add(comment.id)
            return comment
        }
        let placeholderIDs = comments.map(\.id)
        defer { placeholderIDs.forEach(TextCommentsInProgress.remove) }

        // WHEN the server has only the first one
        save(comments: [.make(id: "8", author_id: "3", comment: "some text")], besides: comments[1])
        // THEN
        XCTAssertEqual(ids, [placeholderIDs[1], "8"])
    }

    func test_answerOfTheServer_whenItIsOlderThanTheComment_shouldKeepIt() {
        Clock.mockNow(Date.make(year: 2025, month: 9, day: 15))
        defer { Clock.reset() }
        let sent = SubmissionComment.save(.make(id: "9"), for: .make(), replacing: "some id", in: databaseClient)

        // WHEN the question was asked before the comment
        save(comments: [.make(id: "8")], besides: sent)
        // THEN
        XCTAssertEqual(ids, ["8", "9"])

        // WHEN the comment is still missing two minutes later
        Clock.mockNow(Date.make(year: 2025, month: 9, day: 15, minute: 2))
        save(comments: [.make(id: "8")], besides: sent)
        // THEN
        XCTAssertEqual(ids, ["8"])
    }

    private func save(comments: [APISubmissionComment], besides comment: SubmissionComment) {
        let answer = APISubmission.make(assignment_id: comment.assignmentID, submission_comments: comments, user_id: comment.userID)
        Submission.save(answer, in: databaseClient)
    }

    private var ids: Set<String> {
        let comments: [SubmissionComment] = databaseClient.fetch()
        return Set(comments.map(\.id).filter { !$0.hasPrefix("submission-") })
    }

    func test_removeLeftOver_shouldKeepWhatThisRunOfTheAppSends() throws {
        let sent = SubmissionComment.make(from: .make(id: "7"))
        let leftOver = SubmissionComment.make(from: .make(id: "8"))
        let onItsWay = SubmissionComment.make(from: .make(id: "9"))
        leftOver.id = SubmissionComment.placeholderID("some batch")
        onItsWay.id = SubmissionComment.placeholderID("42")
        TextCommentsInProgress.add(onItsWay.id)
        defer { TextCommentsInProgress.remove(onItsWay.id) }
        let idsToKeep = Set([sent.id, onItsWay.id])
        try databaseClient.save()

        SubmissionComment.removeLeftOver(env: environment)

        waitUntil(5, shouldFail: true) {
            let comments: [SubmissionComment] = databaseClient.fetch()
            return Set(comments.map(\.id)) == idsToKeep
        }
    }
}
