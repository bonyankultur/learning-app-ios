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

final class NotificationChannelsViewControllerTests: CoreTestCase {

    func test_header_whenAnUpdateFails_shouldShowAboveTheSavedRows() {
        let testee = NotificationChannelsViewController.create(type: .email)
        api.mock(GetCommunicationChannels(), value: [.make(address: "some address", id: "42", type: .email)])
        testee.refresh()
        waitUntil(5, shouldFail: true) { testee.rows.count == 1 }
        XCTAssertEqual(testee.tableView.tableHeaderView is NotUpdatedHeader, false)

        // WHEN
        api.mock(GetCommunicationChannels(), error: URLError(.timedOut))
        testee.refresh()
        // THEN
        waitUntil(5, shouldFail: true) { testee.tableView.tableHeaderView is NotUpdatedHeader }
        XCTAssertEqual(testee.rows.count, 1)

        // WHEN the server answers again
        api.mock(GetCommunicationChannels(), value: [.make(address: "some address", id: "42", type: .email)])
        testee.refresh()
        // THEN
        waitUntil(5, shouldFail: true) { !(testee.tableView.tableHeaderView is NotUpdatedHeader) }
    }
}
