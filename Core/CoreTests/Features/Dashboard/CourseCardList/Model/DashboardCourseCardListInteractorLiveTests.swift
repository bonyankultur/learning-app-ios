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

final class DashboardCourseCardListInteractorLiveTests: CoreTestCase {

    func test_state_whenTheFirstCourseComesAndTheCardsAnswerLast_shouldBeData() {
        mockCourses([])
        let testee = DashboardCourseCardListInteractorLive(env: environment, showOnlyTeacherEnrollment: false)
        waitUntil(5, shouldFail: true) { testee.state.value == .empty }

        // WHEN the courses answer first
        let cards = mockCourses([.make(id: "42")])
        cards.suspend()
        let subscription = testee.refresh().sink { _ in }
        let courses = environment.subscribe(GetDashboardCourses())
        waitUntil(5, shouldFail: true) { !cards.queue.isEmpty && !courses.isEmpty }
        drainMainQueue()
        // THEN there is no card yet
        XCTAssertNotEqual(testee.state.value, .data)

        // WHEN
        cards.resume()
        // THEN
        waitUntil(5, shouldFail: true) { testee.state.value == .data }
        XCTAssertEqual(testee.courseCardList.value.map(\.id), ["42"])
        subscription.cancel()
    }

    func test_state_whenAllCardsCome_shouldChangeOneTimeFromLoadingToData() {
        mockCourses([.make(id: "42")])
        let testee = DashboardCourseCardListInteractorLive(env: environment, showOnlyTeacherEnrollment: false)
        var states: [StoreState] = []
        let subscription = testee.state.sink { states.append($0) }

        waitUntil(5, shouldFail: true) { states.last == .data }
        drainMainQueue()

        XCTAssertEqual(states.filter { $0 != .loading }, [.data])
        subscription.cancel()
    }

    func test_isNotUpdated_whenTheServerDoesNotAnswer_shouldBeTrueAndTheCardsStay() {
        mockCourses([.make(id: "42")])
        let testee = DashboardCourseCardListInteractorLive(env: environment, showOnlyTeacherEnrollment: false)
        var isNotUpdated = false
        let subscription = testee.isNotUpdated.sink { isNotUpdated = $0 }
        waitUntil(5, shouldFail: true) { testee.state.value == .data }
        XCTAssertEqual(isNotUpdated, false)

        api.mock(GetDashboardCards.coursesRequest, error: URLError(.timedOut))
        XCTAssertFinish(testee.refresh())

        waitUntil(5, shouldFail: true) { isNotUpdated }
        XCTAssertEqual(testee.state.value, .data)
        XCTAssertEqual(testee.courseCardList.value.map(\.id), ["42"])
        subscription.cancel()
    }

    // MARK: - Private helpers

    /// - returns: The request of the cards.
    @discardableResult
    private func mockCourses(_ courses: [APICourse]) -> APIMock {
        api.mock(GetDashboardCourses(), value: courses)
        api.mock(GetDashboardCardPositionsRequest(), value: .init(dashboard_positions: [:]))
        return api.mock(GetDashboardCards.coursesRequest, value: courses)
    }
}
