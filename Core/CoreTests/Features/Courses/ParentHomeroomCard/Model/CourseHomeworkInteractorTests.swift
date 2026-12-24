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
import Combine
import XCTest

final class CourseHomeworkInteractorTests: CoreTestCase {

    private static let testData = (
        now: Date.make(year: 2025, month: 9, day: 15, hour: 9),
        soon: Date.make(year: 2025, month: 9, day: 20, hour: 10),
        later: Date.make(year: 2025, month: 9, day: 27, hour: 10),
        past: Date.make(year: 2025, month: 9, day: 6, hour: 10),
        studentID: "42",
        courseIDs: ["7", "8"]
    )
    private lazy var testData = Self.testData

    private var testee: CourseHomeworkInteractor!
    private var subscriptions: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        Clock.mockNow(testData.now)
        testee = .init(env: environment)
        subscriptions = []
    }

    override func tearDown() {
        testee = nil
        subscriptions = nil
        Clock.reset()
        super.tearDown()
    }

    func test_homework_shouldHaveAnswerForEachCourse() {
        api.mock(request, value: [
            .make(course_id: "7", plannable_id: "1", plannable_date: testData.later, submissions: .make()),
            .make(course_id: "7", plannable_id: "2", plannable_date: testData.soon, submissions: .make()),
            .make(course_id: "7", plannable_id: "3", plannable_date: testData.now, submissions: nil)
        ])

        let homework = load()

        XCTAssertEqual(homework?["7"], .init(missingCount: 0, nextDueDate: testData.soon))
        XCTAssertEqual(homework?["8"], .init(missingCount: 0, nextDueDate: nil))
        XCTAssertEqual(homework?["8"]?.text, "No homework right now")
    }

    func test_homework_whenItemsAreMissing_shouldCountOnlyThem() {
        api.mock(request, value: [
            .make(course_id: "7", plannable_id: "1", plannable_date: testData.past, submissions: .make(missing: true)),
            .make(course_id: "7", plannable_id: "2", plannable_date: testData.past, submissions: .make(missing: false)),
            .make(course_id: "7", plannable_id: "3", plannable_date: testData.past, submissions: .make(excused: true, missing: true))
        ])

        XCTAssertEqual(load()?["7"], .init(missingCount: 1, nextDueDate: nil))
    }

    func test_homework_whenRequestFails_shouldFail() {
        api.mock(request, error: NSError.instructureError("some error"))

        XCTAssertEqual(load(), nil)
    }

    // MARK: - Private helpers

    private var request: GetPlannablesRequest {
        GetPlannablesRequest(
            userID: testData.studentID,
            startDate: testData.now.addDays(-180),
            endDate: testData.now.addDays(28),
            contextCodes: testData.courseIDs.map { "course_\($0)" },
            filter: "incomplete_items"
        )
    }

    /// Nil after a failure.
    private func load() -> [String: CourseHomework]? {
        var result: [String: CourseHomework]?
        testee.homework(ofStudent: testData.studentID, inCourses: testData.courseIDs)
            .sink(receiveCompletion: { _ in }, receiveValue: { result = $0 })
            .store(in: &subscriptions)
        drainMainQueue()
        return result
    }
}
