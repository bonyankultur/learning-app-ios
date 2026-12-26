//
// This file is part of Canvas.
// Copyright (C) 2024-present  Instructure, Inc.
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

import Combine
@testable import Core
import Foundation
import TestsFoundation
import XCTest

class GradeListViewModelTests: CoreTestCase {
    func testErrorState() {
        let testee = GradeListViewModel(
            interactor: GradeListInteractorErrorMock(),
            gradeFilterInteractor: GradeFilterInteractorMock(),
            env: PreviewEnvironment.shared,
            scheduler: .immediate
        )
        XCTAssertEqual(testee.state, .error)
    }

    func testEmptyState() {
        let testee = GradeListViewModel(
            interactor: GradeListInteractorEmptySectionsMock(),
            gradeFilterInteractor: GradeFilterInteractorMock(),
            env: PreviewEnvironment.shared,
            scheduler: .immediate
        )
        XCTAssertEqual(testee.state, .empty(emptySections))
    }

    func test_loadSortPreferences() {
        let gradeFilterInteractor = GradeFilterInteractorMock()
        _ = GradeListViewModel(
            interactor: GradeListInteractorEmptySectionsMock(),
            gradeFilterInteractor: gradeFilterInteractor,
            env: PreviewEnvironment.shared,
            scheduler: .immediate
        )
        XCTAssertTrue(gradeFilterInteractor.selectedSortByIdIsCalled)
    }

    func testRefreshState() {
        var states: [GradeListViewModel.ViewState] = []
        let interactor = GradeListInteractorMock(dataToReturn: gradeListData)
        let expectation = expectation(description: "Publisher sends value.")
        let testee = GradeListViewModel(
            interactor: interactor,
            gradeFilterInteractor: GradeFilterInteractorMock(),
            env: PreviewEnvironment.shared,
            scheduler: .immediate
        )

        let subscription = testee.$state
            .sink { _ in

            } receiveValue: { state in
                states.append(state)
                if states.count == 2 {
                    expectation.fulfill()
                }
            }

        testee.pullToRefreshDidTrigger.accept((nil))
        XCTAssertEqual(states[1], .initialLoading)
        waitForExpectations(timeout: 1)
        subscription.cancel()
    }

    func test_getSelectedGradingPeriodId() {
        var states: [GradeListViewModel.ViewState] = []
        let interactor = GradeListInteractorMock(dataToReturn: gradeListData)
        let expectation = expectation(description: "Publisher sends value.")
        let gradeFilterInteractor = GradeFilterInteractorMock()
        gradeFilterInteractor.currentGradingId = "1"
        let testee = GradeListViewModel(
            interactor: interactor,
            gradeFilterInteractor: gradeFilterInteractor,
            env: PreviewEnvironment.shared,
            scheduler: .immediate
        )

        let subscription = testee.$state
            .sink { _ in

            } receiveValue: { state in
                states.append(state)
                if states.count == 2 {
                    expectation.fulfill()
                }
            }

        testee.pullToRefreshDidTrigger.accept((nil))
        XCTAssertEqual(states[1], .initialLoading)
        waitForExpectations(timeout: 1)
        subscription.cancel()
    }

    func testSelectedGradingPeriod() {
        let interactor = GradeListInteractorMock()
        let testee = GradeListViewModel(
            interactor: interactor,
            gradeFilterInteractor: GradeFilterInteractorMock(),
            env: PreviewEnvironment.shared,
            scheduler: .immediate
        )
        testee.didSelectGradingPeriod.accept("999")

        XCTAssertEqual(interactor.ignoreCache, true)
        XCTAssertEqual(interactor.gradingPeriod, "999")
    }

    func testPullToRefresh() {
        var completionCalled = false
        let completion: () -> Void = {
            completionCalled = true
        }
        let interactor = GradeListInteractorMock(dataToReturn: gradeListData)
        let testee = GradeListViewModel(
            interactor: interactor,
            gradeFilterInteractor: GradeFilterInteractorMock(),
            env: PreviewEnvironment.shared,
            scheduler: .immediate
        )
        testee.pullToRefreshDidTrigger.accept(completion)
        XCTAssertEqual(completionCalled, true)
        XCTAssertEqual(interactor.ignoreCache, true)
        XCTAssertEqual(testee.state, .data(gradeListData))
    }

    func testDidSelectAssignment() {
        let router = TestRouter()
        let env = environment
        env.router = router
        let testee = GradeListViewModel(
            interactor: GradeListInteractorMock(),
            gradeFilterInteractor: GradeFilterInteractorMock(),
            env: env,
            scheduler: .immediate
        )
        let assignment = Assignment.make()
        testee.didSelectAssignment.accept((assignment.htmlURL, assignment.id, WeakViewController()))
        XCTAssertEqual(assignment.id, testee.selectedAssignmentId)
        XCTAssertEqual(router.calls[0].0, URLComponents(string: "/courses/1/assignments/1"))
        XCTAssertEqual(router.calls[0].2, RouteOptions.detail)
    }

    func test_navigateToFilter() {
        // Given
        let viewController = WeakViewController()
        let interactor = GradeListInteractorMock(dataToReturn: gradeListData)
        let testee = GradeListViewModel(
            interactor: interactor,
            gradeFilterInteractor: GradeFilterInteractorMock(),
            env: PreviewEnvironment.shared,
            scheduler: .immediate
        )

        // When
        testee.navigateToFilter(viewController: viewController)
        wait(for: [router.showExpectation], timeout: 1)
        // Then
        XCTAssertTrue(router.presented is CoreHostingController<GradeFilterScreen>)
    }

    // MARK: - Saved grades

    func test_init_whenGradesAreSaved_shouldShowThemUntilNewAnswerComes() {
        let interactor = GradeListInteractorSavedMock()
        let testee = makeViewModel(interactor: interactor)

        // THEN it asks the server and shows the saved grades
        XCTAssertEqual(interactor.ignoreCacheOfCalls, [true])
        XCTAssertEqual(testee.state, .data(gradeListData))
        XCTAssertEqual(testee.isNotUpdated, false)

        // WHEN the answer comes
        interactor.answer.send(emptySections)
        // THEN
        XCTAssertEqual(testee.state, .empty(emptySections))
    }

    func test_init_whenGradesAreSavedAndRequestFails_shouldKeepThem() {
        let interactor = GradeListInteractorSavedMock()
        let testee = makeViewModel(interactor: interactor)

        interactor.answer.send(completion: .failure(NSError.internalError()))

        XCTAssertEqual(testee.state, .data(gradeListData))
        XCTAssertEqual(testee.isNotUpdated, true)
    }

    func test_appReturnsToFront_shouldAskAgainWhenGradesAreOlderThanAMinute() {
        let now = Date.make(year: 2025, month: 9, day: 15)
        Clock.mockNow(now)
        defer { Clock.reset() }
        let interactor = GradeListInteractorSavedMock()
        let testee = makeViewModel(interactor: interactor)
        testee.viewDidAppear()
        interactor.answer.send(gradeListData)
        XCTAssertEqual(interactor.ignoreCacheOfCalls.count, 1)

        // WHEN the grades are new
        Clock.mockNow(now.addingTimeInterval(30))
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        // THEN
        XCTAssertEqual(interactor.ignoreCacheOfCalls.count, 1)

        // WHEN they are old, and the app returns two times before the answer
        Clock.mockNow(now.addingTimeInterval(90))
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        // THEN
        XCTAssertEqual(interactor.ignoreCacheOfCalls, [true, true])
        XCTAssertEqual(testee.state, .data(gradeListData))
    }

    func test_retry_whenServerAnswersAgain_shouldShowThatItLoadsAndThenTheGrades() {
        let interactor = GradeListInteractorErrorMock()
        let testee = makeViewModel(interactor: interactor)
        XCTAssertEqual(testee.state, .error)
        interactor.answer = gradeListData
        var states: [GradeListViewModel.ViewState] = []
        let subscription = testee.$state.dropFirst().sink { states.append($0) }

        testee.retry()

        XCTAssertEqual(states.first, .initialLoading)
        XCTAssertEqual(states.last, .data(gradeListData))
        subscription.cancel()
    }

    func test_retry_whenItFailsAgain_shouldShowTheNewReason() {
        let interactor = GradeListInteractorErrorMock()
        interactor.error = URLError(.notConnectedToInternet)
        let testee = makeViewModel(interactor: interactor)
        XCTAssertEqual(testee.loadFailure, .noNetwork)

        interactor.error = NSError.instructureError("some error", code: HttpError.forbidden)
        testee.retry()

        XCTAssertEqual(testee.state, .error)
        XCTAssertEqual(testee.loadFailure, .noAccess)
    }

    private func makeViewModel(interactor: GradeListInteractor) -> GradeListViewModel {
        GradeListViewModel(
            interactor: interactor,
            gradeFilterInteractor: GradeFilterInteractorMock(),
            env: PreviewEnvironment.shared,
            scheduler: .immediate
        )
    }
}

private extension GradeListViewModelTests {
    class GradeListInteractorErrorMock: GradeListInteractor {
        /// Nil as long as the server does not answer.
        var answer: GradeListData?
        var error: Error = NSError.instructureError("some error")

        func loadBaseData(ignoreCache: Bool) -> AnyPublisher<GradeListGradingPeriodData, any Error> {
            guard answer != nil else {
                return Fail(error: error).eraseToAnyPublisher()
            }
            let result = GradeListGradingPeriodData(
                course: .save(.make(), in: singleSharedTestDatabase.viewContext),
                currentlyActiveGradingPeriodID: nil,
                gradingPeriods: []
            )
            return Just(result)
                .setFailureType(to: Error.self)
                .eraseToAnyPublisher()
        }

        var courseID: String { "" }
        func getGrades(
            arrangeBy: GradeArrangementOptions,
            baseOnGradedAssignment: Bool,
            gradingPeriodID: String?,
            ignoreCache: Bool
        ) -> AnyPublisher<Core.GradeListData, Error> {
            guard let answer else {
                return Fail(error: error).eraseToAnyPublisher()
            }
            return Just(answer)
                .setFailureType(to: Error.self)
                .eraseToAnyPublisher()
        }

        func updateGradingPeriod(id _: String?) {}
        func isWhatIfScoreFlagEnabled() -> Bool { false }
    }

    class GradeListInteractorEmptySectionsMock: GradeListInteractor {
        func loadBaseData(ignoreCache: Bool) -> AnyPublisher<GradeListGradingPeriodData, any Error> {
            let result = GradeListGradingPeriodData(
                course: .save(.make(), in: singleSharedTestDatabase.viewContext),
                currentlyActiveGradingPeriodID: nil,
                gradingPeriods: []
            )
            return Just(result)
                .setFailureType(to: Error.self)
                .eraseToAnyPublisher()
        }

        var courseID: String { "" }
        func getGrades(
            arrangeBy: GradeArrangementOptions,
            baseOnGradedAssignment: Bool,
            gradingPeriodID: String?,
            ignoreCache: Bool
        ) -> AnyPublisher<Core.GradeListData, Error> {
            Just(emptySections)
                .setFailureType(to: Error.self)
                .eraseToAnyPublisher()
        }

        func updateGradingPeriod(id _: String?) {}
        func isWhatIfScoreFlagEnabled() -> Bool { false }
    }

    class GradeListInteractorSavedMock: GradeListInteractor {
        let answer = PassthroughSubject<GradeListData, Error>()
        private(set) var ignoreCacheOfCalls: [Bool] = []
        var courseID: String { "" }

        func savedGrades(arrangeBy: GradeArrangementOptions, baseOnGradedAssignment: Bool) -> GradeListData? { gradeListData }

        func loadBaseData(ignoreCache: Bool) -> AnyPublisher<GradeListGradingPeriodData, any Error> {
            let result = GradeListGradingPeriodData(
                course: .save(.make(), in: singleSharedTestDatabase.viewContext),
                currentlyActiveGradingPeriodID: nil,
                gradingPeriods: []
            )
            return Just(result)
                .setFailureType(to: Error.self)
                .eraseToAnyPublisher()
        }

        func getGrades(
            arrangeBy: GradeArrangementOptions,
            baseOnGradedAssignment: Bool,
            gradingPeriodID: String?,
            ignoreCache: Bool
        ) -> AnyPublisher<Core.GradeListData, Error> {
            ignoreCacheOfCalls.append(ignoreCache)
            return answer.first().eraseToAnyPublisher()
        }

        func isWhatIfScoreFlagEnabled() -> Bool { false }
    }

    class GradeListInteractorMock: GradeListInteractor {
        var ignoreCache: Bool?
        var gradingPeriod: String?
        var arrangeBy: GradeArrangementOptions?
        let dataToReturn: GradeListData?
        var courseID: String { "" }

        init(dataToReturn: GradeListData? = nil) {
            self.dataToReturn = dataToReturn
        }

        func loadBaseData(ignoreCache: Bool) -> AnyPublisher<Core.GradeListGradingPeriodData, any Error> {
            let result = GradeListGradingPeriodData(
                course: .save(.make(), in: singleSharedTestDatabase.viewContext),
                currentlyActiveGradingPeriodID: nil,
                gradingPeriods: []
            )
            return Just(result)
                .setFailureType(to: Error.self)
                .eraseToAnyPublisher()
        }

        func getGrades(
            arrangeBy: GradeArrangementOptions,
            baseOnGradedAssignment: Bool,
            gradingPeriodID: String?,
            ignoreCache: Bool
        ) -> AnyPublisher<Core.GradeListData, Error> {
            self.ignoreCache = ignoreCache
            self.arrangeBy = arrangeBy
            gradingPeriod = gradingPeriodID

            if let dataToReturn {
                return Just(dataToReturn)
                    .setFailureType(to: Error.self)
                    .eraseToAnyPublisher()
            } else {
                return Empty()
                    .setFailureType(to: Error.self)
                    .eraseToAnyPublisher()
            }
        }

        func isWhatIfScoreFlagEnabled() -> Bool { false }
    }
}

private let emptySections = GradeListData(
    id: "",
    userID: "",
    courseName: "",
    courseColor: nil,
    assignmentSections: [],
    isGradingPeriodHidden: false,
    gradingPeriods: [],
    currentGradingPeriod: nil,
    totalGradeText: nil
)

private let gradeListData = GradeListData(
    id: "",
    userID: "",
    courseName: "",
    courseColor: nil,
    assignmentSections: [
        AssignmentListSection(id: "1", title: "First group", rows: [.gradeListRow(.init(assignment: .make(), userId: ""))]),
        AssignmentListSection(id: "2", title: "Second group", rows: [.gradeListRow(.init(assignment: .make(), userId: ""))]),
        AssignmentListSection(id: "3", title: "Third group", rows: [.gradeListRow(.init(assignment: .make(), userId: ""))])
    ],
    isGradingPeriodHidden: false,
    gradingPeriods: [.make()],
    currentGradingPeriod: nil,
    totalGradeText: nil
)
