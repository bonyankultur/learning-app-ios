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

final class LoadErrorViewTests: CoreTestCase {

    func test_update_whenShownTwice_shouldAddOneErrorAndTakeItAway() {
        let page = UIView()

        // WHEN
        LoadErrorView.update(in: page, isShown: true) {}
        LoadErrorView.update(in: page, isShown: true) {}
        // THEN
        XCTAssertEqual(page.subviews.count, 1)

        // WHEN
        LoadErrorView.update(in: page, isShown: false) {}
        // THEN
        XCTAssertEqual(page.subviews.count, 0)
    }

    func test_didTapRetry_shouldTakeErrorAwayAndLoadAgain() {
        let page = UIView()
        var retryCount = 0
        LoadErrorView.update(in: page, isShown: true) { retryCount += 1 }

        (page.subviews.first as? LoadErrorView)?.didTapRetry()

        XCTAssertEqual(page.subviews.count, 0)
        XCTAssertEqual(retryCount, 1)
    }

    func test_update_whenReasonChanges_shouldReplaceTheError() {
        let page = UIView()
        let failures = { page.subviews.compactMap { ($0 as? LoadErrorView)?.failure } }

        // WHEN there is no network
        LoadErrorView.update(in: page, isShown: true, error: URLError(.notConnectedToInternet)) {}
        // THEN
        XCTAssertEqual(failures(), [.noNetwork])

        // WHEN the server then says that the page is gone
        LoadErrorView.update(in: page, isShown: true, error: NSError.instructureError("some error", code: HttpError.notFound)) {}
        // THEN
        XCTAssertEqual(failures(), [.noAccess])
    }

    func test_update_whenThePageLoads_shouldShowTheRingUntilThereIsAResult() {
        let page = UIView()
        let shown = { page.subviews.compactMap { $0 as? LoadErrorView } }

        // WHEN
        LoadErrorView.update(in: page, isShown: false, isLoading: true) {}
        LoadErrorView.update(in: page, isShown: false, isLoading: true) {}
        // THEN
        XCTAssertEqual(shown().count, 1)
        XCTAssertEqual(shown().first?.failure, nil)

        // WHEN it fails, and the person tries again
        LoadErrorView.update(in: page, isShown: true) {
            LoadErrorView.update(in: page, isShown: false, isLoading: true) {}
        }
        XCTAssertEqual(shown().map(\.failure), [.serverFault])
        shown().first?.didTapRetry()
        // THEN
        XCTAssertEqual(shown().map(\.failure), [nil])

        // WHEN the answer comes
        LoadErrorView.update(in: page, isShown: false) {}
        // THEN
        XCTAssertEqual(shown().count, 0)
    }

    // MARK: - Telemetry

    func test_update_whenShownTwice_shouldReportTheFailedPageOnce() {
        let receiver = TelemetryReceiverMock()
        SchoolTelemetry.receiver = receiver
        SchoolTelemetry.forgetWhatHappened()
        defer {
            SchoolTelemetry.receiver = nil
            SchoolTelemetry.forgetWhatHappened()
        }
        let page = UIView()

        LoadErrorView.update(in: page, isShown: false) {}
        LoadErrorView.update(in: page, isShown: true) {}
        LoadErrorView.update(in: page, isShown: true) {}

        XCTAssertEqual(receiver.errors.map(\.name), ["screen.failed"])
    }

    // MARK: - Store

    func test_state_whenTheStoreTriesAgain_shouldBeLoadingAndKeepWhatIsSaved() {
        let request = GetCourse(courseID: "some courseID")
        api.mock(request, error: NSError.instructureError("some error"))
        let store = environment.subscribe(request)
        var states: [StoreState] = []
        let subscription = store.statePublisher.sink { states.append($0) }
        XCTAssertEqual(store.isLoadingFirstTime, true)

        // WHEN
        store.refresh(force: true)
        drainMainQueue()
        // THEN
        XCTAssertEqual(store.state, .error)
        XCTAssertEqual(store.isLoadingFirstTime, false)

        // WHEN
        let answer = api.mock(request, error: NSError.instructureError("some error"))
        answer.suspend()
        store.refresh(force: true)
        waitUntil(5, shouldFail: true) { answer.queue.count == 1 }
        drainMainQueue()
        // THEN
        XCTAssertEqual(store.state, .loading)
        XCTAssertEqual(states, [.loading, .error, .loading])

        // WHEN a course is saved, and the server gives no answer
        Course.make(from: .make(id: "some courseID"))
        answer.resume()
        drainMainQueue()
        // THEN
        XCTAssertNotNil(store.error)
        XCTAssertEqual(store.state, .data)
        XCTAssertEqual(states, [.loading, .error, .loading, .data])
        subscription.cancel()
    }

    func test_hasOnlyError_whenDataIsSaved_shouldBeFalse() {
        let request = GetCourse(courseID: "some courseID")
        api.mock(request, error: NSError.instructureError("some error"))
        let store = environment.subscribe(request)
        XCTAssertEqual(store.hasOnlyError, false)

        // WHEN nothing is saved
        store.refresh(force: true)
        // THEN
        XCTAssertEqual(store.hasOnlyError, true)

        // WHEN a course is saved
        Course.make(from: .make(id: "some courseID"))
        store.refresh(force: true)
        // THEN
        XCTAssertEqual(store.hasOnlyError, false)
    }
}
