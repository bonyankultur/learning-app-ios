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

import UIKit

/// Keeps the place in a talk when the room for it changes, for example when an iPad is turned: the newest message, or the part that the person
/// reads further up.
///
/// iOS does not always do that. If all messages had room before and do not have it now, it shows the oldest ones. And who had read further up
/// was at the end after a turn.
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

    enum Move: Equatable {
        case none
        case toEnd
        /// How much of the talk is above the screen, from 0 to 1.
        case toPart(CGFloat)
    }

    /// False while the person reads further up.
    private var isWanted = true
    /// Where the last scroll of the person has ended, as in `Move`. Nil if that was at the end.
    private var readPart: CGFloat?

    /// The own new message must be on the screen, also if the person has read further up.
    mutating func didSend() {
        isWanted = true
        readPart = nil
    }

    /// The finger has left the page, and it stands still.
    mutating func didScroll(isAtEnd: Bool, part: CGFloat) {
        isWanted = isAtEnd
        readPart = isAtEnd ? nil : part
    }

    /// What the page must do now.
    mutating func move(from old: Place, to new: Place) -> Move {
        if old.room == new.room {
            // VoiceOver can have moved the page. But during a turn iOS goes to the end by itself, and that is not the place of the person.
            isWanted = new.isAtEnd && readPart == nil
            return .none
        }
        if isWanted { return new.isAtEnd ? .none : .toEnd }
        // The keyboard or a new message below changes nothing for a person who reads further up.
        guard old.room.width != new.room.width, let readPart else { return .none }
        return .toPart(readPart)
    }
}

/// The page asks the scroll view of iOS itself, and never `ScrollViewProxy.scrollTo`. SwiftUI keeps such a wish and does it again at each turn
/// of an iPad. Beside the list of messages it then moved the talk to the side each time by the width of the list, until the page was empty.
extension UIScrollView {

    /// Only up or down. If all messages have room, they stay where they are.
    func make(_ move: TalkEnd.Move) {
        let top = -adjustedContentInset.top
        let end = contentSize.height + adjustedContentInset.bottom - bounds.height
        guard end > top else { return }
        switch move {
        case .none: return
        case .toEnd: contentOffset.y = end
        case .toPart(let part): contentOffset.y = min(max(contentSize.height * part + top, top), end)
        }
    }

    /// A finger on the page does the same: iOS lets nobody hold a talk beside the screen.
    func takeBackFromTheSide() {
        let side = -adjustedContentInset.left
        if abs(contentOffset.x - side) > 0.5 { contentOffset.x = side }
    }
}
