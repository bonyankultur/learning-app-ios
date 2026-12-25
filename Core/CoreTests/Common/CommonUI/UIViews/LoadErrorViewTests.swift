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
