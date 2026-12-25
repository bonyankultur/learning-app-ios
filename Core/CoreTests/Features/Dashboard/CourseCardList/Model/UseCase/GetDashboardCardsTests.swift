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

final class GetDashboardCardsTests: CoreTestCase {

    private var testee: GetDashboardCards!

    override func setUp() {
        super.setUp()
        testee = .init()
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    // MARK: - All classes

    func test_fetch_whenOneCourseHasAStar_shouldGiveAllClassesAndCourses() {
        mockCourses([
            .make(id: "7", name: "class 1", course_code: "code1", homeroom_course: true, is_favorite: false),
            .make(id: "8", name: "course 1", course_code: "code1/a", is_favorite: true),
            .make(id: "9", name: "course 2", course_code: "code3", is_favorite: false)
        ])

        let cards = fetchCards()

        XCTAssertEqual(cards.map(\.shortName), ["class 1", "course 1", "course 2"])
        XCTAssertEqual(cards.homerooms.map(\.id), ["7"])
        XCTAssertEqual(cards.courses(inHomeroom: cards[0]).map(\.id), ["8"])
        XCTAssertEqual(cards.withoutHomeroomCourses.map(\.id), ["7", "9"])
    }

    func test_fetch_shouldNotAskForTheListThatKnowsStars() {
        mockCourses([.make()])
        let cardsRequest = api.mock(GetDashboardCardsRequest(), value: [])
        cardsRequest.suspend()

        XCTAssertEqual(fetchCards().count, 1)
        XCTAssertEqual(cardsRequest.queue.count, 0)
    }

    func test_fetch_shouldKeepTheFieldsOfACard() {
        mockCourses([.make(
            id: "7",
            name: "some nickname",
            original_name: "some name",
            course_code: "some code",
            course_color: "#112233",
            enrollments: [.make(type: "student"), .make(type: "teacher")],
            term: .make(name: "some term", start_at: Date.make(year: 2025, month: 9, day: 15)),
            homeroom_course: true,
            image_download_url: "https://example.com/image"
        )])

        let card = fetchCards().first

        XCTAssertEqual(card?.shortName, "some nickname")
        XCTAssertEqual(card?.originalName, "some name")
        XCTAssertEqual(card?.courseCode, "some code")
        XCTAssertEqual(card?.k5Color, "#112233")
        XCTAssertEqual(card?.enrollmentType, "TeacherEnrollment")
        XCTAssertEqual(card?.isTeacherEnrollment, true)
        XCTAssertEqual(card?.term, "some term")
        XCTAssertEqual(card?.isHomeroom, true)
        XCTAssertEqual(card?.imageURL, URL(string: "https://example.com/image"))
        XCTAssertEqual(card?.href, URL(string: "/courses/7"))
    }

    func test_term_whenItHasNoDates_shouldBeNil() {
        mockCourses([.make(term: .make(name: "some term"))])

        XCTAssertEqual(fetchCards().first?.term, nil)
    }

    func test_fetch_whenCourseIsNotPublished_shouldShowItOnlyToTeachers() {
        mockCourses([
            .make(id: "7", workflow_state: .unpublished, enrollments: [.make(type: "student")]),
            .make(id: "8", workflow_state: .unpublished, enrollments: [.make(type: "teacher")])
        ])

        XCTAssertEqual(fetchCards().map(\.id), ["8"])
    }

    func test_fetch_whenRequestFails_shouldKeepSavedCards() {
        mockCourses([.make(id: "7")])
        XCTAssertEqual(fetchCards().map(\.id), ["7"])
        api.mock(GetDashboardCards.coursesRequest, error: NSError.internalError())

        XCTAssertEqual(fetchCards().map(\.id), ["7"])
    }

    // MARK: - Order

    func test_order_shouldBeThatOfTheSchool() {
        let courses: [APICourse] = [
            .make(id: "10", name: "name a", course_code: "code2/a"),
            .make(id: "7", name: "name b", course_code: "code2/b"),
            .make(id: "8", name: "name c", course_code: "code1"),
            .make(id: "9", name: "name d", course_code: "code2")
        ]

        // WHEN the school gave places to two of them
        mockCourses(courses, positions: ["course_8": 0, "course_7": 1])
        // THEN the others come last
        XCTAssertEqual(fetchCards().map(\.id), ["8", "7", "9", "10"])

        // WHEN there are no places
        mockCourses(courses, positions: [:])
        // THEN the courses of a class come after it, in the order in which the school made them, not by the alphabet
        XCTAssertEqual(fetchCards().map(\.id), ["9", "7", "10", "8"])
    }

    // MARK: - Private helpers

    private func mockCourses(_ courses: [APICourse], positions: [String: Int] = [:]) {
        api.mock(GetDashboardCards.coursesRequest, value: courses)
        api.mock(GetDashboardCardPositionsRequest(), value: .init(dashboard_positions: positions))
    }

    private func fetchCards() -> [DashboardCard] {
        let fetched = expectation(description: "fetched")
        testee.fetch(environment: environment, force: true) { _, _, _ in
            fetched.fulfill()
        }
        wait(for: [fetched], timeout: 5)
        return databaseClient.fetch(scope: testee.scope)
    }
}
