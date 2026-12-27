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

import Combine
import Foundation

/// Only one sound plays at a time, and none while a person records. Without this, the voice of a student goes into the comment of the teacher.
public enum SoundTurn {

    private static let begins = Notification.Name("SoundTurn.begins")

    /// Call it before a sound or a recording begins.
    /// - parameter owner: The player that begins. Nil for a recording, which stops all of them.
    public static func begin(_ owner: AnyObject?) {
        NotificationCenter.default.post(name: begins, object: owner)
    }

    /// - parameter pause: Keep the place, and leave the audio session open: the next sound needs it, and to close it would stop that one too.
    public static func whenAnotherBegins(than owner: AnyObject, pause: @escaping () -> Void) -> AnyCancellable {
        NotificationCenter.default.publisher(for: begins)
            .sink { [weak owner] notification in
                guard let owner, notification.object as AnyObject? !== owner else { return }
                pause()
            }
    }
}
