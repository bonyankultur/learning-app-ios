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

import Foundation

/// The longest recording, for hand-ins and for recorded comments. It is about 5 MB, and the server takes files up to 10 MB.
enum RecordingLimit {
    static let duration: TimeInterval = 10 * 60
    private static let countdown: TimeInterval = 60

    static var reachedText: String {
        String(localized: "The recording stopped after \(Int(duration / 60)) minutes.", bundle: .core)
    }

    static func isReached(at time: TimeInterval) -> Bool {
        time >= duration
    }

    /// The time that is left, only in the last minute.
    static func timeLeftText(at time: TimeInterval) -> String? {
        let timeLeft = duration - time
        guard timeLeft <= countdown else { return nil }
        let seconds = max(0, Int(timeLeft.rounded(.up)))
        let clock = String(format: "%d:%02d", seconds / 60, seconds % 60)
        return String(localized: "\(clock) left", bundle: .core)
    }
}
