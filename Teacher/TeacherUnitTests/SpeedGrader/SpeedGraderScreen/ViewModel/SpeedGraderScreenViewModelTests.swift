//
// This file is part of Canvas.
// Copyright (C) 2025-present  Instructure, Inc.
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

import XCTest
import CoreData
import Combine
@testable import Core
@testable import Teacher
import TestsFoundation
import SwiftUI

class SpeedGraderScreenViewModelTests: TeacherTestCase {
    private var testee: SpeedGraderScreenViewModel!
    private var interactorMock: SpeedGraderInteractorMock!

    override func setUp() {
        super.setUp()
        interactorMock = SpeedGraderInteractorMock()
        testee = SpeedGraderScreenViewModel(interactor: interactorMock, environment: environment)
    }

    override func tearDown() {
        testee = nil
        interactorMock = nil
        super.tearDown()
    }

    // MARK: - Outputs

    func test_isPostPolicyButtonVisible_whenOnlyTeachersHaveALogin_shouldBeFalse() {
        useSchool(["pupils": false])

        interactorMock.state.send(.data)

        XCTAssertSingleOutputEquals(testee.$state.filter { $0 != .loading }, .data(loadingOverlay: false))
        XCTAssertEqual(testee.isPostPolicyButtonVisible, false)
    }

    func test_interactorState_mapsToViewModelStateState() {
        XCTAssertEqual(testee.state, .loading)
        XCTAssertEqual(testee.isPostPolicyButtonVisible, false)

        interactorMock.state.send(.data)
        XCTAssertSingleOutputEquals(testee.$state.filter { $0 != .loading }, .data(loadingOverlay: false))
        XCTAssertEqual(testee.isPostPolicyButtonVisible, true)

        interactorMock.state.send(.error(.submissionNotFound))
        XCTAssertSingleOutputEquals(testee.$state.filter { $0 != .data(loadingOverlay: false) }, .empty)
        XCTAssertEqual(testee.isPostPolicyButtonVisible, false)

        interactorMock.state.send(.error(.unexpectedError(NSError.internalError())))
        XCTAssertSingleOutputEquals(testee.$state.filter { $0 != .empty }, .error)
    }

    func test_interactorContextInfo_mapsToViewModelContextInfo() {
        let contextInfo = SpeedGraderContextInfo(
            courseName: "Test Assignment",
            courseColor: .red,
            assignmentName: "Test Course"
        )

        // WHEN
        interactorMock.contextInfo.send(contextInfo)

        XCTAssertEqual(testee.navigationTitle, contextInfo.assignmentName)
        XCTAssertEqual(testee.navigationSubtitle, contextInfo.courseName)
        XCTAssertEqual(testee.navigationBarColor, UIColor(Color.red))
    }

    func test_interactorData_mapsToViewModelData() {
        let pagesController = PagesViewController()
        interactorMock.mockData(viewContext: databaseClient)
        interactorMock.state.send(.data)
        XCTAssertEqual(interactorMock.isLoadCalled, true)

        // WHEN
        testee.didShowPagesViewController.send(pagesController)

        // THEN
        XCTAssertTrue(pagesController.children.allSatisfy { $0 is CoreHostingController<SpeedGraderPageView> })
    }

    func test_didTransitionTo_pausesPlayback() {
        let pagesViewController = MockPagesViewController()
        let page = UIViewController()

        // WHEN
        testee.pagesViewController(pagesViewController, didTransitionTo: page)

        // THEN
        XCTAssertTrue(pagesViewController.webViewPlaybackPaused)
        XCTAssertTrue(pagesViewController.mediaPlaybackPaused)
    }

    func test_didTransitionTo_shouldSayWhichStudentItIs() {
        let pages = PagesViewController()
        interactorMock.mockData(viewContext: databaseClient)
        testee.didShowPagesViewController.send(pages)
        var shown: [String] = []
        let subscription = testee.shownUserID.sink { shown.append($0) }

        testee.pagesViewController(pages, didTransitionTo: pages.currentPage)

        XCTAssertEqual(shown, [interactorMock.data?.submissions.first?.userID])

        // WHEN the app comes back, the page can be old
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        // THEN
        XCTAssertEqual(shown.count, 2)
        XCTAssertEqual(shown.first, shown.last)
        subscription.cancel()
    }

    func test_lastShownUserID_shouldBeTheFirstStudentUntilASwipe() {
        let assignment = Assignment.save(.make(id: "7"), in: databaseClient, updateSubmission: false, updateScoreStatistics: false)
        interactorMock.data = SpeedGraderData(
            assignment: assignment,
            submissions: ["3", "4"].map { Submission.save(.make(assignment_id: "7", id: "s\($0)", user_id: $0), in: databaseClient) },
            focusedSubmissionIndex: 1
        )
        let pages = PagesViewController()
        XCTAssertEqual(testee.lastShownUserID, nil)

        // WHEN
        testee.didShowPagesViewController.send(pages)
        // THEN
        XCTAssertEqual(testee.lastShownUserID, "4")

        // WHEN
        let other = testee.pagesViewController(pages, pageBefore: pages.currentPage)
        XCTAssertNotNil(other)
        other.map { testee.pagesViewController(pages, didTransitionTo: $0) }
        // THEN
        XCTAssertEqual(testee.lastShownUserID, "3")

        // WHEN the list is loaded again
        testee.didShowPagesViewController.send(PagesViewController())
        // THEN
        XCTAssertEqual(testee.lastShownUserID, "4")
    }

    func test_data_whenAHandInIsMadeNew_shouldGiveTheNewOneOfTheSameStudent() throws {
        let assignment = Assignment.make(from: .make(id: "7"), in: databaseClient)
        let old = Submission.make(from: .make(assignment_id: "7", user_id: "3"), in: databaseClient)
        old.fetchedGroup = .init(id: "42", name: "some group")
        let data = SpeedGraderData(assignment: assignment, submissions: [old], focusedSubmissionIndex: 0)
        XCTAssertEqual(data.submission(at: 0, in: databaseClient) === old, true)

        // WHEN
        databaseClient.delete([old])
        let new = Submission.make(from: .make(assignment_id: "7", user_id: "3"), in: databaseClient)

        // THEN
        XCTAssertEqual(data.submission(at: 0, in: databaseClient) === new, true)
        XCTAssertEqual(new.fetchedGroup?.name, "some group")
        XCTAssertEqual(data.userIDs, ["3"])
    }

    // MARK: - User Actions

    func test_didTapPostPolicyButton() {
        // WHEN
        testee.didTapPostPolicyButton.send(WeakViewController())

        // THEN
        let expectedRoute = "/\(interactorMock.context.pathComponent)/assignments/\(interactorMock.assignmentID)/post_policy"
        XCTAssertEqual(router.lastRoutedTo(expectedRoute, withOptions: .modal(embedInNav: true, addDoneButton: true)), true)
    }

    func test_didTapDoneButton() {
        let controller = UIViewController()

        // WHEN
        testee.didTapDoneButton.send(WeakViewController(controller))

        // THEN
        wait(for: [router.dismissExpectation])
        XCTAssertEqual(router.dismissed, controller)
    }

    func test_didTapDoneButton_shouldFirstCloseTheField() {
        let controller = UIViewController()
        let field = UITextField()
        controller.view.addSubview(field)
        window.rootViewController = controller
        XCTAssertEqual(field.becomeFirstResponder(), true)
        var wasDismissed: Bool?
        field.addAction(UIAction { [router] _ in wasDismissed = router.dismissed != nil }, for: .editingDidEnd)

        testee.didTapDoneButton.send(WeakViewController(controller))

        XCTAssertEqual(wasDismissed, false)
        XCTAssertEqual(router.dismissed, controller)
    }
}

class SpeedGraderInteractorMock: SpeedGraderInteractor {
    var gradeStatusInteractor: GradeStatusInteractor = GradeStatusInteractorMock()
    var submissionWordCountInteractor: SubmissionWordCountInteractor = SubmissionWordCountInteractorMock()
    var customGradebookColumnsInteractor: CustomGradebookColumnsInteractor = CustomGradebookColumnsInteractorMock()

    var state = CurrentValueSubject<SpeedGraderInteractorState, Never>(.loading)
    var data: SpeedGraderData?
    var contextInfo = CurrentValueSubject<SpeedGraderContextInfo?, Never>(nil)

    var assignmentID: String = "assignmentID"
    var userID: String = "userID"
    var context: Context = .course("courseID")

    private(set) var isLoadCalled = false

    func load() {
        isLoadCalled = true
    }

    private(set) var isRefreshSubmissionCalled = false
    func refreshSubmission(forUserId: String) -> AnyPublisher<Void, Error> {
        isRefreshSubmissionCalled = true
        return Publishers.typedJust()
    }

    func mockData(viewContext: NSManagedObjectContext) {
        let assignment = Assignment.save(.make(), in: viewContext, updateSubmission: false, updateScoreStatistics: false)
        let submission = Submission.save(.make(), in: viewContext)

        data = SpeedGraderData(
            assignment: assignment,
            submissions: [submission],
            focusedSubmissionIndex: 0
        )
    }
}

private class MockPagesViewController: PagesViewController {
    var webViewPlaybackPaused = false
    var mediaPlaybackPaused = false

    override func pauseWebViewPlayback() {
        webViewPlaybackPaused = true
    }

    override func pauseMediaPlayback() {
        mediaPlaybackPaused = true
    }
}
