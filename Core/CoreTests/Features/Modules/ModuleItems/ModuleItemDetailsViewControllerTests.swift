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
import XCTest
@testable import TestsFoundation
import Combine

class ModuleItemDetailsViewControllerTests: CoreTestCase {
    class DetailViewController: UIViewController {}

    var subscriptions = Set<AnyCancellable>()
    lazy var controller = ModuleItemDetailsViewController
        .create(env: environment, courseID: "1", moduleID: "2", itemID: "3")

    override func tearDown() {
        super.tearDown()
        subscriptions.removeAll()
    }

    func testLayout() {
        router.mock("/courses/1/files/2?origin=module_item_details") { [environment] in
            FileDetailsViewController
                .create(context: .course("1"), fileID: "2", environment: environment)
        }
        api.mock(controller.store, value: .make(
            id: "3",
            content: .file("2"),
            url: URL(string: "/courses/1/files/2")!
        ))
        api.mock(controller.course, value: .make(id: "1", name: "Course One"))
        api.mock(controller.colors, value: APICustomColors(custom_colors: [ "course_1": "#f00" ]))
        controller.view.layoutIfNeeded()
        XCTAssertTrue(controller.errorView.isHidden)
        XCTAssertTrue(controller.lockedView.isHidden)
        XCTAssertFalse(controller.container.isHidden)
        XCTAssertNotNil(controller.children.first as? FileDetailsViewController)
        // The storyboard has no word for it, so this one comes from the texts that are translated.
        XCTAssertEqual(controller.lockedStateLabel.text, "Locked")
        XCTAssertEqual(controller.lockExplanation.superview, controller.lockExplanationPlace)
        XCTAssertEqual(controller.lockExplanation.configuration.websiteDataStore, WebStore.current)

        if #available(iOS 26, *) {
            XCTAssertEqual(controller.navigationItem.title, "File Details")
            XCTAssertEqual(controller.navigationItem.subtitle, "Course One")
        } else {
            XCTAssertEqual(controller.titleSubtitleView.title, "File Details")
            XCTAssertEqual(controller.titleSubtitleView.subtitle, "Course One")
        }
    }

    func testError() {
        router.mock("/?origin=module_item_details") { DetailViewController() }
        api.mock(controller.store, error: NSError.internalError())
        controller.view.layoutIfNeeded()
        XCTAssertFalse(controller.errorView.isHidden)
        XCTAssertTrue(controller.container.isHidden)

        api.mock(controller.store, value: .make(id: "3", url: URL(string: "/")))
        controller.errorView.retry()
        XCTAssertTrue(controller.errorView.isHidden)
        XCTAssertFalse(controller.container.isHidden)
    }

    // MARK: - Saved item

    func test_savedItem_shouldBeShownAtOnceAndStayWhenTheAnswerIsTheSame() {
        let request = api.mock(controller.store, value: saveItem())
        request.suspend()

        // WHEN
        controller.view.layoutIfNeeded()
        // THEN
        let page = controller.children.first
        XCTAssertEqual(page is DetailViewController, true)
        XCTAssertEqual(controller.spinnerView.isHidden, true)
        page?.navigationItem.title = "some file"

        // WHEN the answer comes
        request.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(controller.children.first, page)
        XCTAssertEqual(controller.errorView.isHidden, true)
        if #available(iOS 26, *) { XCTAssertEqual(controller.navigationItem.title, "some file") }
    }

    func test_savedItem_whenThereIsNoAnswer_shouldStay() {
        saveItem()
        api.mock(controller.store, error: URLError(.timedOut))

        controller.view.layoutIfNeeded()
        drainMainQueue()

        XCTAssertEqual(controller.children.first is DetailViewController, true)
        XCTAssertEqual(controller.errorView.isHidden, true)
    }

    func test_savedItem_whenTheServerRefusesIt_shouldGiveItsPlaceToTheError() {
        let errors: [Error] = [
            NSError.instructureError("some error", code: HttpError.notFound),
            NSError.instructureError("some error", code: HttpError.forbidden),
            APIError.unauthorized(localizedMessage: "some error")
        ]
        for error in errors {
            saveItem()
            let controller = makeController()
            api.mock(controller.store, error: error)

            controller.view.layoutIfNeeded()
            drainMainQueue()

            XCTAssertEqual(controller.children.isEmpty, true)
            XCTAssertEqual(controller.errorView.isHidden, false)
        }
    }

    func test_savedItem_whenThePersonGoesOnBeforeTheAnswer_shouldStillCountAsSeen() {
        let item = saveItem(completionRequirement: .make(type: .must_view, completed: false))
        var isSeen = false
        api.mock(PostMarkModuleItemRead(courseID: "1", moduleID: "2", moduleItemID: "3")) { _ in
            isSeen = true
            return (nil, nil, nil)
        }
        let request = api.mock(GetModuleItem(courseID: "1", moduleID: "2", itemID: "3"), value: item)
        request.suspend()
        weak var page: ModuleItemDetailsViewController?

        // WHEN the person leaves. Without the pool, the storyboard holds the page until the end of the test.
        autoreleasepool {
            let controller = makeController()
            controller.view.layoutIfNeeded()
            page = controller
        }
        XCTAssertNotNil(page)
        XCTAssertEqual(isSeen, false)
        request.resume()
        // THEN
        waitUntil(5, shouldFail: true) { isSeen }
        waitUntil(5, shouldFail: true) { page == nil }
    }

    func test_savedLock_shouldShowOnlyAfterTheAnswer() {
        saveItem(isLocked: true)
        let request = api.mock(controller.store, value: makeItem(isLocked: false))
        request.suspend()

        // WHEN
        controller.view.layoutIfNeeded()
        // THEN
        XCTAssertEqual(controller.lockedView.isHidden, true)
        XCTAssertEqual(controller.spinnerView.isHidden, false)
        XCTAssertEqual(controller.children.isEmpty, true)

        // WHEN the lock is open since
        request.resume()
        // THEN
        waitUntil(5, shouldFail: true) { controller.children.first is DetailViewController }
        XCTAssertEqual(controller.lockedView.isHidden, true)
        XCTAssertEqual(controller.spinnerView.isHidden, true)
    }

    func test_savedLock_whenThereIsNoAnswer_shouldOfferToLoadAgain() {
        saveItem(isLocked: true)
        api.mock(controller.store, error: URLError(.timedOut))

        controller.view.layoutIfNeeded()
        drainMainQueue()

        XCTAssertEqual(controller.lockedView.isHidden, true)
        XCTAssertEqual(controller.errorView.isHidden, false)
    }

    func test_lock_whenTheItemBeforeIsDone_shouldAskAgain() {
        api.mock(controller.store, value: saveItem(isLocked: true))
        controller.view.layoutIfNeeded()
        waitUntil(5, shouldFail: true) { controller.lockedView.isHidden == false }

        api.mock(controller.store, value: makeItem(isLocked: false))
        NotificationCenter.default.post(name: .moduleItemRequirementCompleted, object: nil)

        waitUntil(5, shouldFail: true) { controller.children.first is DetailViewController }
        XCTAssertEqual(controller.lockedView.isHidden, true)
    }

    func test_lock_whenAnItemIsDoneDuringTheQuestion_shouldAskOneMoreTime() {
        var questions = 0
        let answersWithLock = 2
        let request = mockItem { [unowned self] in
            questions += 1
            return makeItem(isLocked: questions <= answersWithLock)
        }
        controller.view.layoutIfNeeded()
        waitUntil(5, shouldFail: true) { controller.lockedView.isHidden == false }
        XCTAssertEqual(questions, 1)

        // WHEN another item is done while the page waits, and the answer is older than that
        request.suspend()
        postItemDone()
        postItemDone()
        request.resume()
        // THEN
        waitUntil(5, shouldFail: true) { controller.children.first is DetailViewController }
        XCTAssertEqual(questions, 3)
    }

    func test_lock_whenItStaysAfterAnItemIsDone_shouldAskOnlyOneMoreTime() {
        var questions = 0
        let request = mockItem { [unowned self] in
            questions += 1
            return makeItem(isLocked: true)
        }
        controller.view.layoutIfNeeded()
        waitUntil(5, shouldFail: true) { controller.lockedView.isHidden == false }

        // WHEN
        request.suspend()
        postItemDone()
        postItemDone()
        request.resume()
        waitForLateAnswers()
        // THEN
        XCTAssertEqual(questions, 3)
        XCTAssertEqual(controller.lockedView.isHidden, false)
    }

    func test_lock_whenItTakesTheInnerPageAway_shouldTakeItsButtonsToo() {
        let request = api.mock(controller.store, value: makeItem(isLocked: true, completionRequirement: .make(type: .must_mark_done, completed: false)))
        saveItem(completionRequirement: .make(type: .must_mark_done, completed: false))
        request.suspend()
        controller.view.layoutIfNeeded()
        controller.children.first?.navigationItem.rightBarButtonItems = [UIBarButtonItem()]
        XCTAssertEqual(controller.navigationItem.rightBarButtonItems?.count, 2)

        request.resume()

        waitUntil(5, shouldFail: true) { controller.lockedView.isHidden == false }
        XCTAssertEqual(controller.navigationItem.rightBarButtonItems ?? [], [])
    }

    // MARK: - Seen

    func test_seen_whenThePersonHasLeftBeforeTheContentCame_shouldNotCount() {
        // WHEN the page still had its ring
        var isSeen = mockSeen()
        let request = mockItem { [unowned self] in makeItem(isLocked: false, completionRequirement: mustView) }
        request.suspend()
        controller.view.layoutIfNeeded()
        controller.personDidLeave()
        request.resume()
        waitForLateAnswers()
        // THEN
        XCTAssertEqual(isSeen(), false)
        XCTAssertEqual(controller.children.isEmpty, true)

        // WHEN the page was locked
        isSeen = mockSeen()
        var isLocked = true
        mockItem { [unowned self] in makeItem(isLocked: isLocked, completionRequirement: mustView) }
        controller = makeController()
        controller.view.layoutIfNeeded()
        waitUntil(5, shouldFail: true) { controller.lockedView.isHidden == false }
        controller.personDidLeave()
        isLocked = false
        postItemDone()
        waitForLateAnswers()
        // THEN
        XCTAssertEqual(isSeen(), false)
        XCTAssertEqual(controller.children.isEmpty, true)
    }

    func test_seen_whenThePageIsCovered_shouldCountOnlyWhenThePersonComesBack() {
        let isSeen = mockSeen()
        let request = mockItem { [unowned self] in makeItem(isLocked: false, completionRequirement: mustView) }
        request.suspend()
        controller.view.layoutIfNeeded()

        // WHEN the answer comes behind another page
        controller.viewDidDisappear(false)
        request.resume()
        waitForLateAnswers()
        // THEN
        XCTAssertEqual(isSeen(), false)

        // WHEN
        controller.viewDidAppear(false)
        // THEN
        waitUntil(5, shouldFail: true) { isSeen() }
    }

    func test_lock_whenThePageIsCovered_shouldAskOnlyWhenThePersonComesBack() {
        var questions = 0
        mockItem { [unowned self] in
            questions += 1
            return makeItem(isLocked: questions == 1)
        }
        controller.view.layoutIfNeeded()
        waitUntil(5, shouldFail: true) { controller.lockedView.isHidden == false }

        // WHEN
        controller.viewDidDisappear(false)
        postItemDone()
        waitForLateAnswers()
        // THEN
        XCTAssertEqual(questions, 1)

        // WHEN
        controller.viewDidAppear(false)
        // THEN
        waitUntil(5, shouldFail: true) { controller.children.first is DetailViewController }
        XCTAssertEqual(questions, 2)
    }

    func test_seen_whenTheAccountChangesBeforeTheAnswer_shouldGoOutForThePersonOfThePage() {
        environment.api = API(.make(accessToken: "some token 1", userID: "7"))
        var authorization: String?
        api.mock(PostMarkModuleItemRead(courseID: "1", moduleID: "2", moduleItemID: "3")) { request in
            authorization = request.value(forHTTPHeaderField: "Authorization")
            return (nil, nil, nil)
        }
        saveItem(completionRequirement: mustView)
        let request = mockItem { [unowned self] in makeItem(isLocked: false, completionRequirement: mustView) }
        request.suspend()
        controller.view.layoutIfNeeded()

        // WHEN
        environment.api = API(.make(accessToken: "some token 2", userID: "42"))
        request.resume()

        // THEN
        waitUntil(5, shouldFail: true) { authorization != nil }
        XCTAssertEqual(authorization, "Bearer some token 1")
    }

    // MARK: - Private helpers

    private var mustView: CompletionRequirement { .make(type: .must_view, completed: false) }

    /// - returns: Tells if the app has sent that the item is seen.
    private func mockSeen() -> () -> Bool {
        var isSeen = false
        api.mock(PostMarkModuleItemRead(courseID: "1", moduleID: "2", moduleItemID: "3")) { _ in
            isSeen = true
            return (nil, nil, nil)
        }
        return { isSeen }
    }

    @discardableResult
    private func mockItem(_ answer: @escaping () -> APIModuleItem) -> APIMock {
        router.mock("/courses/1/pages/2?origin=module_item_details") { DetailViewController() }
        return api.mock(GetModuleItem(courseID: "1", moduleID: "2", itemID: "3").request) { _ in (answer(), nil, nil) }
    }

    private func postItemDone() {
        NotificationCenter.default.post(name: .moduleItemRequirementCompleted, object: nil)
    }

    /// For something that must not happen.
    private func waitForLateAnswers() {
        RunLoop.current.run(until: Date() + 0.5)
    }

    private func makeController() -> ModuleItemDetailsViewController {
        .create(env: environment, courseID: "1", moduleID: "2", itemID: "3")
    }

    @discardableResult
    private func saveItem(
        isLocked: Bool = false,
        completionRequirement: CompletionRequirement? = nil
    ) -> APIModuleItem {
        router.mock("/courses/1/pages/2?origin=module_item_details") { DetailViewController() }
        let item = makeItem(isLocked: isLocked, completionRequirement: completionRequirement)
        ModuleItem.save(item, forCourse: "1", in: databaseClient)
        try? databaseClient.save()
        return item
    }

    private func makeItem(isLocked: Bool, completionRequirement: CompletionRequirement? = nil) -> APIModuleItem {
        .make(
            id: "3",
            module_id: "2",
            content: .page("2"),
            url: URL(string: "/courses/1/pages/2")!,
            content_details: .make(locked_for_user: isLocked),
            completion_requirement: completionRequirement
        )
    }

    func testExternalURL() {
        api.mock(controller.store, value: .make(
            id: "3",
            title: "URL Item Title",
            content: .externalURL(URL(string: "https://apple.com")!)
        ))
        controller.view.layoutIfNeeded()
        let details = controller.children.first as! ExternalURLViewController
        XCTAssertEqual(details.name, "URL Item Title")
        XCTAssertEqual(details.url, URL(string: "https://apple.com"))
        XCTAssertEqual(details.courseID, "1")
    }

    func testExternalTool() {
        api.mock(controller.store, value: .make(
            id: "3",
            title: "LTI Item Title",
            content: .externalTool("5", URL(string: "https://lti.app")!)
        ))
        controller.view.layoutIfNeeded()
        let details = controller.children.first as! LTIViewController
        XCTAssertEqual(details.tools.context.contextType, .course)
        XCTAssertEqual(details.tools.context.id, "1")
        XCTAssertEqual(details.tools.id, "5")
        XCTAssertEqual(details.tools.launchType, .module_item)
        XCTAssertEqual(details.tools.moduleID, "2")
        XCTAssertEqual(details.tools.moduleItemID, "3")
        XCTAssertEqual(details.name, "LTI Item Title")
        XCTAssertEqual(details.openButton.titleLabel?.text?.lowercased().contains("quiz"), false)
    }

    func testQuizLTI() {
        api.mock(controller.store, value: .make(
            id: "3",
            title: "LTI Item Title",
            content: .externalTool("5", URL(string: "https://lti.app")!),
            quiz_lti: true
        ))
        controller.view.layoutIfNeeded()
        let details = controller.children.first as! LTIViewController
        XCTAssertEqual(details.openButton.titleLabel?.text?.lowercased().contains("quiz"), true)
    }

    func testLockedForUser() {
        api.mock(controller.store, value: .make(
            id: "3",
            title: "This is a page",
            content: .page("1"),
            content_details: .make(locked_for_user: true, lock_explanation: "Locked for reasons")
        ))
        controller.view.layoutIfNeeded()
        XCTAssertEqual(controller.children.count, 0)
        XCTAssertFalse(controller.lockedView.isHidden)
        XCTAssertEqual(controller.lockedTitleLabel.text, "This is a page")
    }

    func testLockedForUserTeacherApp() {
        environment.app = .teacher
        router.mock("/courses/1/quizzes/2?origin=module_item_details") {
            DetailViewController()
        }
        api.mock(controller.store, value: .make(
            id: "3",
            title: "Discuss this thing!",
            content: .quiz("2"),
            url: URL(string: "/courses/1/quizzes/2")!,
            content_details: .make(locked_for_user: true, lock_explanation: "Locked for reasons")
        ))
        controller.view.layoutIfNeeded()
        XCTAssertNotNil(controller.children.first as? DetailViewController)
        XCTAssertTrue(controller.lockedView.isHidden)
    }

    func testAssignmentLockedForUser() {
        router.mock("/courses/1/assignments/2?origin=module_item_details") {
            DetailViewController()
        }
        api.mock(controller.store, value: .make(
            id: "3",
            title: "Submit this thing!",
            content: .assignment("2"),
            url: URL(string: "/courses/1/assignments/2")!,
            content_details: .make(locked_for_user: true, lock_explanation: "Locked for reasons")
        ))
        controller.view.layoutIfNeeded()
        XCTAssertNotNil(controller.children.first as? DetailViewController)
        XCTAssertTrue(controller.lockedView.isHidden)
    }

    func testDiscussionLockedForUser() {
        router.mock("/courses/1/discussions/2?origin=module_item_details") {
            DetailViewController()
        }
        api.mock(controller.store, value: .make(
            id: "3",
            title: "Submit this thing!",
            content: .discussion("2"),
            url: URL(string: "/courses/1/discussions/2")!,
            content_details: .make(locked_for_user: true, lock_explanation: "Locked for reasons")
        ))
        controller.view.layoutIfNeeded()
        XCTAssertNotNil(controller.children.first as? DetailViewController)
        XCTAssertTrue(controller.lockedView.isHidden)
    }

    func testQuizzesLockedForUser() {
        router.mock("/courses/1/quizzes/2?origin=module_item_details") {
            DetailViewController()
        }
        api.mock(controller.store, value: .make(
            id: "3",
            title: "Submit this thing!",
            content: .quiz("2"),
            url: URL(string: "/courses/1/quizzes/2")!,
            content_details: .make(locked_for_user: true, lock_explanation: "Locked for reasons")
        ))
        controller.view.layoutIfNeeded()
        XCTAssertNotNil(controller.children.first as? DetailViewController)
        XCTAssertTrue(controller.lockedView.isHidden)
    }

    func testMarkAsDone() {
        let expectation = XCTestExpectation(description: "notification sent")

        NotificationCenter.default.publisher(for: .moduleItemRequirementCompleted)
            .first()
            .sink { _ in expectation.fulfill() }
            .store(in: &subscriptions)

        api.mock(controller.store, value: .make(
            id: "3",
            completion_requirement: .make(type: .must_mark_done, completed: false)
        ))
        let task = api.mock(PutMarkModuleItemDone(courseID: "1", moduleID: "2", moduleItemID: "3", done: true), value: APINoContent())
        task.suspend()
        controller.view.layoutIfNeeded()
        XCTAssertEqual(controller.navigationItem.rightBarButtonItems?.count, 1)
        let options = controller.navigationItem.rightBarButtonItems!.first!
        XCTAssertNoThrow(options.target!.perform(options.action, with: options))
        let alert = router.presented as! UIAlertController
        let markAsDone = alert.actions.first as! AlertAction
        XCTAssertEqual(markAsDone.title, "Mark as Done")
        markAsDone.handler?(markAsDone)
        router.dismiss()
        XCTAssertFalse(controller.spinnerView.isHidden)
        task.resume()
        XCTAssertTrue(controller.spinnerView.isHidden)
        wait(for: [expectation], timeout: 1)
    }

    func testMarkAsViewed() {
        router.mock("/?origin=module_item_details") { DetailViewController() }
        let expectation = XCTestExpectation(description: "notification sent")

        NotificationCenter.default.publisher(for: .moduleItemRequirementCompleted)
            .sink { _ in expectation.fulfill() }
            .store(in: &subscriptions)

        api.mock(controller.store, value: .make(
            id: "3",
            url: .make(),
            completion_requirement: .make(type: .must_view, completed: false)
        ))
        controller.view.layoutIfNeeded()
        wait(for: [expectation], timeout: 1)
    }

    func testMarkAsViewedWhenCompletedNilDoesNotPostNotification() {
        router.mock("/?origin=module_item_details") { DetailViewController() }
        let expectation = XCTestExpectation(description: "notification was sent when it should not have been")
        expectation.isInverted = true

        NotificationCenter.default.publisher(for: .moduleItemRequirementCompleted)
            .sink { _ in expectation.fulfill() }
            .store(in: &subscriptions)

        api.mock(controller.store, value: .make(
            id: "3",
            url: .make(),
            completion_requirement: .make(type: .must_view, completed: nil)
        ))
        controller.view.layoutIfNeeded()
        wait(for: [expectation], timeout: 1)
    }

    func testReportsScreenViewForLoadedChildViewController() {
        let mockRemoteLogHandler = MockRemoteLogHandler()
        RemoteLogger.shared.handler = mockRemoteLogHandler
        router.mock("/courses/1/assignments/2?origin=module_item_details") {
            DetailViewController()
        }
        router.mockTemplate(for: URL(string: "/courses/1/assignments/2?origin=module_item_details")!, template: "/courses/:courseId")
        api.mock(controller.store,
                 value: .make(
                    id: "3",
                    title: "Submit this thing!",
                    content: .assignment("2"),
                    url: URL(string: "/courses/1/assignments/2")!,
                    content_details: .make())
        )
        controller.view.layoutIfNeeded()

        XCTAssertEqual(
            mockRemoteLogHandler.breadCrumbs.last,
            "Routing to: /courses/:courseId (DetailViewController)"
        )
    }
}
