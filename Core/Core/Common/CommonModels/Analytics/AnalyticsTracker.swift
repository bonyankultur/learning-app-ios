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

import Foundation

/// The one place where a statistics service can be connected.
///
/// The upstream app sent its statistics to services of its own maker. This copy keeps the calls all over the app but has
/// no receiver, so it collects and sends nothing. The app is used by children: set `Analytics.tracker` only for a service
/// that the school has chosen and approved.
public protocol AnalyticsTracker: AnyObject {
    func startSession(completion: @escaping () -> Void)
    func endSession()
    func track(_ name: String, parameters: [String: Any]?)
    func trackScreen(_ name: String, attributes: [String: String], duration: TimeInterval)
}
