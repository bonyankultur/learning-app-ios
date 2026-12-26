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

final class ContextCardViewModelTests: CoreTestCase {

    func test_shouldShowMessageButton() {
        // WHEN
        mockPermission(canSend: true)
        var testee = makeViewModel(userID: "7")
        // THEN
        XCTAssertEqual(testee.shouldShowMessageButton, true)

        // WHEN it is the card of the person
        testee = makeViewModel(userID: "42")
        // THEN
        XCTAssertEqual(testee.shouldShowMessageButton, false)

        // WHEN the server does not allow it
        mockPermission(canSend: false)
        testee = makeViewModel(userID: "7")
        // THEN
        XCTAssertEqual(testee.shouldShowMessageButton, false)
    }

    func test_shouldShowMessageButton_whenItIsChildView_shouldBeFalse() {
        mockPermission(canSend: true)
        environment.currentSession = currentSession.childView(of: .make(id: "42"))

        XCTAssertEqual(makeViewModel(userID: "7").shouldShowMessageButton, false)
    }

    func test_gradingPeriodsDidUpdate_whenTheServerIsSilent_shouldNotAskForMore() {
        api.mock(GetGradingPeriods(courseID: "1"), error: URLError(.timedOut))
        let request = api.mock(GetEnrollmentsRequest(context: .course("1"), gradingPeriodID: nil, states: [.active]))
        request.suspend()
        let testee = makeViewModel(userID: "7")

        testee.gradingPeriods.refresh(force: true)
        waitUntil(5, shouldFail: true) { testee.gradingPeriods.error != nil }

        XCTAssertEqual(request.queue.count, 0)
    }

    // MARK: - Private helpers

    private func mockPermission(canSend: Bool) {
        api.mock(GetContextPermissions(context: .course("1"), permissions: [.sendMessages]), value: .make(send_messages: canSend))
    }

    private func makeViewModel(userID: String) -> ContextCardViewModel {
        let viewModel = ContextCardViewModel(courseID: "1", userID: userID, currentUserID: "42", env: environment)
        viewModel.permissions.refresh(force: true)
        return viewModel
    }
}
