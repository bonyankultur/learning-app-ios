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

import CoreGraphics

/// Keeps the newest message on the screen when the room for the talk changes, for example when an iPad with an open keyboard is turned.
///
/// iOS does that by itself, but not when all messages had room before and do not have it now: then it shows the oldest ones.
struct TalkEnd {

    /// Where the page stands, and in how much room.
    struct Place: Equatable {
        struct Room: Equatable {
            let width: CGFloat
            /// Without what lies behind the bar at the top, the field and the keyboard.
            let height: CGFloat
            let contentHeight: CGFloat
        }

        let room: Room
        let isAtEnd: Bool

        init(offset: CGFloat, container: CGSize, topInset: CGFloat, bottomInset: CGFloat, contentHeight: CGFloat) {
            room = Room(width: container.width, height: container.height - topInset - bottomInset, contentHeight: contentHeight)
            // A part of a line does not count.
            isAtEnd = offset + container.height - bottomInset >= contentHeight - 8
        }
    }

    /// False while the person reads further up. Then nothing moves the page.
    private var isWanted = true

    /// The own new message must be on the screen, also if the person has read further up.
    mutating func didSend() {
        isWanted = true
    }

    /// Whether the page must go to the end now.
    mutating func mustScroll(from old: Place, to new: Place) -> Bool {
        // The same room, so it was a finger or VoiceOver that has moved the page.
        if old.room == new.room {
            isWanted = new.isAtEnd
            return false
        }
        return isWanted && !new.isAtEnd
    }
}
