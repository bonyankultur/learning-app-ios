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
import Combine
@testable import Core
@testable import Teacher

class RubricsViewModelTests: TeacherTestCase {

    // MARK: - Properties

    private var viewModel: RubricsViewModel!
    private var interactor: RubricGradingInteractorMock!
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Setup and Teardown

    override func setUp() {
        super.setUp()
        interactor = RubricGradingInteractorMock()
    }

    override func tearDown() {
        viewModel = nil
        interactor = nil
        cancellables.removeAll()
        super.tearDown()
    }

    // MARK: - Initialization Tests

    func test_init_createsCriterionViewModels() {
        let apiAssignment = APIAssignment.make(rubric: [.make(id: "rubric1"), .make(id: "rubric2")])
        viewModel = RubricsViewModel(assignment: .make(from: apiAssignment), submission: .make(), interactor: interactor, router: router)

        // Then
        XCTAssertEqual(viewModel.criterionViewModels.count, 2)
    }

    // MARK: - Sum

    func test_sum_shouldFollowTheChoices() {
        let assignment = Assignment.make(from: .make(rubric: [.make(id: "rubric1", points: 1), .make(id: "rubric2", points: 2)]))
        assignment.rubricPointsPossible = 3
        viewModel = RubricsViewModel(assignment: assignment, submission: .make(), interactor: interactor, router: router)
        // THEN nothing is chosen, and a zero would look like a result
        XCTAssertEqual(viewModel.sum, "– / \(String.format(pts: 3))")
        XCTAssertEqual(viewModel.accessibleSum, "No points yet")

        // WHEN there is only a note
        interactor.assessmentsSubject.send(["rubric1": .init(comments: "some note")])
        // THEN
        XCTAssertEqual(viewModel.sum, "– / \(String.format(pts: 3))")

        // WHEN the choice is 0
        interactor.assessmentsSubject.send(["rubric1": .init(points: 0, rating_id: "r0")])
        // THEN
        XCTAssertEqual(viewModel.sum, "0 / \(String.format(pts: 3))")
        XCTAssertEqual(viewModel.accessibleSum, "0 out of \(String.format(points: 3))")

        // WHEN
        interactor.assessmentsSubject.send(["rubric1": .init(points: 0), "rubric2": .init(points: 2)])
        interactor.totalRubricScore.send(2)
        // THEN
        XCTAssertEqual(viewModel.sum, "2 / \(String.format(pts: 3))")

        // WHEN the matrix has no points
        assignment.hideRubricPoints = true
        viewModel = RubricsViewModel(assignment: assignment, submission: .make(), interactor: interactor, router: router)
        // THEN
        XCTAssertEqual(viewModel.sum, nil)
    }

    // MARK: - Error

    func test_showSaveError_whenTwoPagesUseOneSender_shouldBeSaidOnceAndNameTheStudent() {
        let submission = Submission.make(from: .make(user: .make(name: "Firstname Lastname")))
        let older = RubricsViewModel(assignment: .make(), submission: submission, interactor: interactor, router: router)
        viewModel = RubricsViewModel(assignment: .make(), submission: submission, interactor: interactor, router: router)

        interactor.showSaveError.send(NSError.internalError())

        XCTAssertEqual(router.viewControllerCalls.count, 1)
        XCTAssertEqual((router.presented as? UIAlertController)?.title, "The rubric for Firstname Lastname was not saved.")
        // The page stays, and it keeps the choice.
        XCTAssertEqual(interactor.takeBackCount, 0)
        withExtendedLifetime(older) {}
    }

    func test_showSaveError_shouldGiveAReasonOnlyIfThereIsOneForAPerson() {
        viewModel = RubricsViewModel(assignment: .make(), submission: .make(), interactor: interactor, router: router)

        interactor.showSaveError.send(NSError.internalError())
        XCTAssertEqual((router.presented as? UIAlertController)?.message, nil)

        interactor.showSaveError.send(NSError.instructureError("some reason"))
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "some reason")
    }

    func test_showSaveError_afterOK_shouldTakeTheChoiceBackAndPutTheNoteIntoItsField() throws {
        let assignment = Assignment.make(from: .make(rubric: [.make(id: "rubric1", points: 1)]))
        viewModel = RubricsViewModel(assignment: assignment, submission: .make(), interactor: interactor, router: router)
        let criterion = try XCTUnwrap(viewModel.criterionViewModels.first)
        interactor.onReadError = { [unowned self] in interactor.assessmentsSubject.send(["rubric1": .init(comments: "old note")]) }
        interactor.assessmentsSubject.send(["rubric1": .init(comments: "new note", points: 1)])

        // WHEN
        interactor.showSaveError.send(NSError.internalError())
        // THEN the choice stays while the question is open
        XCTAssertEqual(interactor.readErrorCount, 0)
        XCTAssertEqual(criterion.userPoints, 1)

        // WHEN
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        (alert.actions.first as? AlertAction)?.handler?(AlertAction())
        // THEN
        XCTAssertEqual(interactor.readErrorCount, 1)
        XCTAssertEqual(criterion.userPoints, nil)
        XCTAssertEqual(criterion.userComment, "old note")
        XCTAssertEqual(criterion.typedNote, "new note")
        XCTAssertEqual(criterion.hasEarlierNote, true)

        // WHEN the server has the note all the same
        interactor.assessmentsSubject.send(["rubric1": .init(comments: "new note")])
        // THEN
        XCTAssertEqual(criterion.typedNote, nil)
    }

    func test_showSaveError_whileThePageCloses_shouldBeALineOnTheNextPage() {
        final class ClosingPage: UIViewController {
            override var isBeingDismissed: Bool { true }
        }
        var lines: [String] = []
        viewModel = RubricsViewModel(
            assignment: .make(),
            submission: .make(),
            interactor: interactor,
            router: router,
            sayOnOtherPage: { line, _ in lines.append(line) }
        )
        let page = ClosingPage()
        viewModel.controller = WeakViewController(page)

        interactor.showSaveError.send(NSError.internalError())

        XCTAssertEqual(lines, ["The rubric for a student was not saved."])
        XCTAssertEqual(router.viewControllerCalls.count, 0)
        XCTAssertEqual(interactor.takeBackCount, 1)
        withExtendedLifetime(page) {}
    }

    func test_showSaveError_whileSomethingIsOpenOverThePage_shouldSayALineAndTakeTheChoiceBack() throws {
        final class CoveredPage: UIViewController {
            var cover: UIViewController?
            override var presentedViewController: UIViewController? { cover }
        }
        var lines: [String] = []
        viewModel = RubricsViewModel(
            assignment: .make(from: .make(rubric: [.make(id: "rubric1", points: 1)])),
            submission: .make(),
            interactor: interactor,
            router: router,
            sayOnOtherPage: { line, _ in lines.append(line) }
        )
        let page = CoveredPage()
        page.cover = UIViewController()
        viewModel.controller = WeakViewController(page)
        interactor.onTakeBack = { [unowned self] in interactor.assessmentsSubject.send([:]) }
        interactor.assessmentsSubject.send(["rubric1": .init(comments: "some note", points: 1)])

        // WHEN
        interactor.showSaveError.send(NSError.internalError())
        // THEN
        XCTAssertEqual(lines, ["The rubric for a student was not saved."])
        XCTAssertEqual(router.viewControllerCalls.count, 0)
        XCTAssertEqual(viewModel.criterionViewModels.first?.userPoints, nil)
        XCTAssertEqual(viewModel.criterionViewModels.first?.typedNote, "some note")

        // WHEN nothing is open any more
        page.cover = nil
        interactor.showSaveError.send(NSError.internalError())
        // THEN
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(router.viewControllerCalls.count, 1)
        withExtendedLifetime(page) {}
    }

    func test_showSaveError_whenTheSystemShowsNoQuestion_shouldSayALine() {
        var lines: [String] = []
        viewModel = RubricsViewModel(
            assignment: .make(),
            submission: .make(),
            interactor: interactor,
            router: router,
            sayOnOtherPage: { line, _ in lines.append(line) }
        )
        // The page is on the screen, and the router of the tests shows nothing.
        let page = UIViewController()
        window.rootViewController = page
        page.loadViewIfNeeded()
        window.layoutIfNeeded()
        viewModel.controller = WeakViewController(page)

        interactor.showSaveError.send(NSError.internalError())

        XCTAssertEqual(page.view.window == nil, false)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(interactor.takeBackCount, 1)
    }

    // MARK: - Combine Publisher Tests

    func test_isSaving_isBoundToInteractor() {
        viewModel = RubricsViewModel(assignment: .make(), submission: .make(), interactor: interactor, router: router)
        let expectation = XCTestExpectation(description: "isSaving should update when interactor's isSaving updates")

        viewModel.$isSaving
            .dropFirst() // Ignore initial value
            .sink { isSaving in
                XCTAssertTrue(isSaving)
                expectation.fulfill()
            }
            .store(in: &cancellables)

        // When
        interactor.isSaving.send(true)

        // Then
        wait(for: [expectation], timeout: 1.0)
    }
}
