//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

import Foundation
import XCTest

/// - parameters:
///   - timeout: Only the time in which the main thread was free to work counts. One turn of it can take seconds on a busy Mac, for example when
///     XCTest looks up the code of a first warning. All that waits for the main thread gets its turn only after that.
public func waitUntil(
    _ timeout: TimeInterval = 10,
    shouldFail: Bool = false,
    file: StaticString = #file,
    line: UInt = #line,
    failureMessage: @autoclosure () -> String = "waitUntil timed out",
    predicate: () -> Bool
) {
    let turn: TimeInterval = 0.1
    var timeLeft = timeout
    while !predicate() {
        if timeLeft <= 0 {
            if shouldFail {
                XCTFail(failureMessage(), file: (file), line: line)
            }
            break
        }
        let start = Date()
        RunLoop.current.run(until: start + turn)
        timeLeft -= min(Date().timeIntervalSince(start), turn)
    }
}
