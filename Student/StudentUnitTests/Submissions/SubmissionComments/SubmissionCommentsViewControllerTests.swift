//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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
@testable import Core
@testable import TestsFoundation
@testable import Student
import XCTest

class SubmissionCommentsViewControllerTests: StudentTestCase {
    var context = Context(.course, id: "1")
    var assignmentID  = "2"
    var userID = "3"
    var submissionID = "4"
    lazy var submissionPresenter: SubmissionDetailsPresenter = SubmissionDetailsPresenter(
        env: env,
        view: DummyView(),
        context: context,
        assignmentID: assignmentID,
        userID: userID
    )
    lazy var controller: SubmissionCommentsViewController = SubmissionCommentsViewController.create(
        env: env,
        context: context,
        assignmentID: assignmentID,
        userID: userID,
        submissionID: submissionID,
        submissionPresenter: submissionPresenter
    )
    var tableView: UITableView {
        return controller.tableView!
    }

    func testLayout() {
        Clock.mockNow(Date())
        api.mock(controller.presenter!.commentsStore, value: .make(
            assignment_id: assignmentID,
            attempt: 1,
            id: submissionID,
            submission_comments: [
                .make(
                    id: "1",
                    author: .make(display_name: "Jane Doe (She/Her)", pronouns: nil),
                    comment: "This is a comment",
                    created_at: Clock.now.addDays(-1)
                ),
                .make(
                    id: "2",
                    author: .make(display_name: "Ron Burgandy", pronouns: nil),
                    comment: "This is a comment",
                    created_at: Clock.now.addDays(-2)
                )
            ],
            submission_type: .online_upload,
            user: .make(short_name: "John Smith", pronouns: "He/Him"),
            user_id: userID
        ))
        api.mock(controller.presenter!.assignment, value: .make(
            course_id: ID(context.id),
            id: ID(assignmentID)
        ))
        controller.view.layoutIfNeeded()
        XCTAssertEqual(tableView.dataSource?.tableView(tableView, numberOfRowsInSection: 0), 6)
        XCTAssertEqual(headerCell(atRow: 1).authorNameLabel?.text, "Jane Doe (She/Her)")
        XCTAssertEqual(headerCell(atRow: 3).authorNameLabel?.text, "Ron Burgandy")
        XCTAssertEqual(headerCell(atRow: 5).authorNameLabel?.text, "John Smith (He/Him)")

        Clock.reset()
    }

    func test_refreshForNotice_shouldKeepTheTextThatIsWritten() {
        mockComments(ids: ["1"])
        controller.view.layoutIfNeeded()
        XCTAssertNotNil(controller.noticeRefresh)
        controller.addCommentTextView.text = "some text"

        mockComments(ids: ["1", "2"])
        let refreshed = expectation(description: "refreshed")
        controller.presenter?.commentsStore.refresh(force: true) { _ in refreshed.fulfill() }
        wait(for: [refreshed], timeout: 2)

        XCTAssertEqual(controller.presenter?.comments.contains { $0.id == "2" }, true)
        XCTAssertEqual(controller.addCommentTextView.text, "some text")
    }

    func test_notUpdatedLine_whenAnUpdateFails_shouldStandAboveTheFieldAndKeepTheText() throws {
        mockComments(ids: ["7"])
        controller.view.layoutIfNeeded()
        waitUntil(5, shouldFail: true) { controller.presenter?.comments.isEmpty == false }
        controller.addCommentTextView.text = "some text"
        XCTAssertNil(notUpdatedLine)

        // WHEN
        api.mock(controller.presenter!.commentsStore, error: URLError(.timedOut))
        controller.presenter?.commentsStore.refresh(force: true)
        // THEN
        waitUntil(5, shouldFail: true) { notUpdatedLine != nil }
        controller.view.layoutIfNeeded()
        let line = try XCTUnwrap(notUpdatedLine)
        XCTAssertEqual(line.frame.maxY, controller.addCommentView.frame.minY, accuracy: 0.5)
        // The list is upside down.
        XCTAssertEqual(tableView.contentInset.top, line.bounds.height, accuracy: 0.5)
        XCTAssertEqual(controller.addCommentTextView.text, "some text")
        XCTAssertEqual(controller.presenter?.comments.contains { $0.id == "7" }, true)

        // WHEN the keyboard moves the field
        controller.keyboardSpace.constant += 200
        controller.view.layoutIfNeeded()
        // THEN
        XCTAssertEqual(line.frame.maxY, controller.addCommentView.frame.minY, accuracy: 0.5)

        // WHEN the server answers again
        mockComments(ids: ["7"])
        controller.presenter?.commentsStore.refresh(force: true)
        // THEN
        waitUntil(5, shouldFail: true) { notUpdatedLine == nil }
        XCTAssertEqual(tableView.contentInset.top, 0)
        XCTAssertEqual(controller.addCommentTextView.text, "some text")
    }

    private var notUpdatedLine: NotUpdatedLine? {
        controller.view.subviews.lazy.compactMap { $0 as? NotUpdatedLine }.first
    }

    // MARK: - Draft

    func test_typedComment_shouldBeThereAgainUntilItHasArrived() throws {
        let root = URL.Directories.temporary.appendingPathComponent("SubmissionCommentsViewControllerTests", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let store = TextDraftStore(folder: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
        let draft = try XCTUnwrap(CommentDraft(assignmentID: assignmentID, userID: userID, env: env, store: store))
        let request = PutSubmissionGradeRequest(
            courseID: context.id,
            assignmentID: assignmentID,
            userID: userID,
            body: .init(comment: .init(text: "some text", forGroup: true, attempt: nil), submission: nil)
        )
        controller.presenter?.draft = draft
        controller.view.layoutIfNeeded()

        // WHEN
        controller.addCommentTextView.text = "some text"
        controller.textViewDidChange(controller.addCommentTextView)
        // THEN
        XCTAssertEqual(draft.text, "some text")

        // WHEN the page opens again
        let newPage = SubmissionCommentsViewController.create(
            env: env, context: context, assignmentID: assignmentID, userID: userID, submissionID: submissionID,
            submissionPresenter: submissionPresenter
        )
        newPage.presenter?.draft = draft
        newPage.view.layoutIfNeeded()
        // THEN
        XCTAssertEqual(newPage.addCommentTextView.text, "some text")
        XCTAssertEqual(newPage.addCommentButton.isEnabled, true)

        // WHEN the server refuses it
        api.mock(request, error: NSError.instructureError("some error"))
        newPage.addCommentButtonPressed(newPage.addCommentButton)
        // THEN
        waitUntil(5, shouldFail: true) { newPage.addCommentTextView.text == "some text" }
        XCTAssertEqual(draft.text, "some text")

        // WHEN the person has typed the next one before the refusal
        newPage.addCommentTextView.text = "some other text"
        newPage.textViewDidChange(newPage.addCommentTextView)
        newPage.giveBack("some text")
        // THEN
        XCTAssertEqual(newPage.addCommentTextView.text, "some text\n\nsome other text")
        XCTAssertEqual(draft.text, "some text\n\nsome other text")

        // WHEN it arrives
        newPage.addCommentTextView.text = "some text"
        newPage.textViewDidChange(newPage.addCommentTextView)
        api.mock(request, value: .make(submission_comments: [.make(comment: "some text")]))
        newPage.addCommentButtonPressed(newPage.addCommentButton)
        // THEN
        XCTAssertEqual(newPage.addCommentTextView.text, "")
        waitUntil(5, shouldFail: true) { draft.text == nil }
    }

    // MARK: - Colours

    func test_ownComment_shouldHaveTheColourOfTheSchoolAndWhiteText() {
        useBrand(primary: "#0F5F63")
        mockComments(ids: ["1"], authorID: env.currentSession?.userID)
        controller.view.layoutIfNeeded()

        let count = tableView.dataSource?.tableView(tableView, numberOfRowsInSection: 0) ?? 0
        let cells = (0..<count).map { cell(atRow: $0) as UITableViewCell }
        let row = cells.firstIndex { $0 is SubmissionCommentTextCell }
        let textCell = row.flatMap { cells[$0] as? SubmissionCommentTextCell }
        let headerCell = row.flatMap { cells[$0 + 1] as? SubmissionCommentHeaderCell }

        XCTAssertEqual(textCell?.chatBubbleView?.tintColor.hexString(for: .light), Brand.shared.primary.hexString(for: .light))
        XCTAssertEqual(headerCell?.chatBubbleView?.tintColor.hexString(for: .light), Brand.shared.primary.hexString(for: .light))
        XCTAssertEqual(textCell?.commentLabel?.textColor, .white)
    }

    // MARK: - Private helpers

    private func useBrand(primary: String) {
        let brand = Brand.shared
        addTeardownBlock { Brand.shared = brand }
        Brand.shared = Brand(response: .make(button_primary_text: "#ffffff", primary: primary), headerImage: nil, institutionLogo: nil)
    }

    private func mockComments(ids: [String], authorID: String? = "1") {
        api.mock(controller.presenter!.commentsStore, value: .make(
            assignment_id: assignmentID,
            attempt: 1,
            id: submissionID,
            submission_comments: ids.map { .make(id: $0, author_id: ID(authorID), comment: "some comment") },
            user_id: userID
        ))
    }
}

extension SubmissionCommentsViewControllerTests {
    func headerCell(atRow row: Int) -> SubmissionCommentHeaderCell {
        return cell(atRow: row)
    }

    func attemptCell(atRow row: Int) -> SubmissionCommentAttemptCell {
        return cell(atRow: row)
    }

    func cell<T>(atRow row: Int) -> T where T: UITableViewCell {
        return tableView.dataSource?.tableView(tableView, cellForRowAt: IndexPath(row: row, section: 0)) as! T
    }
}

private class DummyView: UIViewController, SubmissionDetailsViewProtocol {
    func reload() {}
    func reloadNavBar() {}
    func showLoadError(_ error: Error?) {}
    func embed(_ controller: UIViewController?) {}
    func embedInDrawer(_ controller: UIViewController?) {}
    var color: UIColor?
    var titleSubtitleView = TitleSubtitleView()
}
