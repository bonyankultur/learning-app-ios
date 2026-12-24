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

import XCTest
@testable import Core

final class RecordingLimitTests: XCTestCase {

    func test_isReached() {
        XCTAssertEqual(RecordingLimit.isReached(at: 599.9), false)
        XCTAssertEqual(RecordingLimit.isReached(at: 600), true)
        XCTAssertEqual(RecordingLimit.isReached(at: 600.1), true)
    }

    func test_timeLeftText_shouldCountDownInTheLastMinute() {
        XCTAssertEqual(RecordingLimit.timeLeftText(at: 539.9), nil)
        XCTAssertEqual(RecordingLimit.timeLeftText(at: 540), "1:00 left")
        XCTAssertEqual(RecordingLimit.timeLeftText(at: 552.5), "0:48 left")
        XCTAssertEqual(RecordingLimit.timeLeftText(at: 600.1), "0:00 left")
    }

    func test_reachedText() {
        XCTAssertEqual(RecordingLimit.reachedText, "The recording stopped after 10 minutes.")
    }
}
