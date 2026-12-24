//
// This file is part of Canvas.
// Copyright (C) 2026-present  Instructure, Inc.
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
import Foundation

final class AnalyticsTrackerMock: AnalyticsTracker {

    var startSessionCallsCount = 0
    var endSessionCallsCount = 0
    var trackInput: (name: String, parameters: [String: Any]?)?
    var trackCallsCount = 0
    var trackScreenInput: (name: String, attributes: [String: String], duration: TimeInterval)?

    func startSession(completion: @escaping () -> Void) {
        startSessionCallsCount += 1
        completion()
    }

    func endSession() {
        endSessionCallsCount += 1
    }

    func track(_ name: String, parameters: [String: Any]?) {
        trackInput = (name, parameters)
        trackCallsCount += 1
    }

    func trackScreen(_ name: String, attributes: [String: String], duration: TimeInterval) {
        trackScreenInput = (name, attributes, duration)
    }
}
