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
import XCTest

final class SoundTurnTests: XCTestCase {

    func test_begin_shouldPauseAllOthers() {
        let owners = [NSObject(), NSObject()]
        var paused: [Int] = []
        let subscriptions = owners.enumerated().map { index, owner in
            SoundTurn.whenAnotherBegins(than: owner) { paused.append(index) }
        }

        // WHEN one of them begins
        SoundTurn.begin(owners[0])
        // THEN
        XCTAssertEqual(paused, [1])

        // WHEN a person records
        paused = []
        SoundTurn.begin(nil)
        // THEN
        XCTAssertEqual(paused.sorted(), [0, 1])
        subscriptions.forEach { $0.cancel() }
    }
}
