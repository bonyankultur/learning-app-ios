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

import Combine
@testable import Core
import TestsFoundation
import XCTest

final class SavedDataStoreTests: CoreTestCase {

    private var testee: SavedDataStore<GetCourses>!
    private var subscriptions: Set<AnyCancellable>!
    private var ids: [String]!
    private var errors: [Bool]!

    override func setUp() {
        super.setUp()
        subscriptions = []
        ids = nil
        errors = []
    }

    override func tearDown() {
        testee = nil
        subscriptions = nil
        ids = nil
        errors = nil
        super.tearDown()
    }

    func test_entities_whenTheFirstLoadFails_shouldGiveTheSavedOnesAndTheError() {
        Course.save(.make(id: "7"), in: databaseClient)
        try? databaseClient.save()
        api.mock(GetCourses(), error: URLError(.timedOut))

        observe()

        waitUntil(5, shouldFail: true) { ids == ["7"] }
        XCTAssertEqual(errors.last, true)
    }

    func test_error_whenNothingIsSaved_shouldComeBeforeTheEmptyList() {
        api.mock(GetCourses(), error: URLError(.timedOut))
        testee = SavedDataStore(ReactiveStore(useCase: GetCourses(), environment: environment))
        var events: [String] = []
        testee.error.sink { if $0 != nil { events.append("error") } }.store(in: &subscriptions)
        testee.entities().sink { _ in events.append("list") }.store(in: &subscriptions)

        waitUntil(5, shouldFail: true) { events.contains("list") }

        XCTAssertEqual(events.first, "error")
    }

    func test_refresh_whenItFails_shouldKeepTheListUntilTheNextAnswer() {
        api.mock(GetCourses(), value: [.make(id: "7")])
        observe()
        waitUntil(5, shouldFail: true) { ids == ["7"] }
        XCTAssertEqual(errors, [false])

        // WHEN
        api.mock(GetCourses(), error: URLError(.timedOut))
        XCTAssertFinish(testee.refresh())
        // THEN
        XCTAssertEqual(errors.last, true)
        XCTAssertEqual(ids, ["7"])

        // WHEN the server answers again
        api.mock(GetCourses(), value: [.make(id: "42")])
        XCTAssertFinish(testee.refresh())
        // THEN
        XCTAssertEqual(errors.last, false)
        waitUntil(5, shouldFail: true) { ids.contains("42") }
    }

    // MARK: - Private helpers

    private func observe() {
        testee = SavedDataStore(ReactiveStore(useCase: GetCourses(), environment: environment))
        testee.error.sink { [unowned self] in errors.append($0 != nil) }.store(in: &subscriptions)
        testee.entities().sink { [unowned self] in ids = $0.map(\.id) }.store(in: &subscriptions)
    }
}
