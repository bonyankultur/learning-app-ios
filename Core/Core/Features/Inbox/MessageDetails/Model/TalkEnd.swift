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
            /// With few messages iOS adds the empty space above them here. After a turn that comes some milliseconds later, as a step of its own.
            let topInset: CGFloat
            let contentHeight: CGFloat
        }

        let room: Room
        let isAtEnd: Bool
        fileprivate let offset: CGFloat
        /// The offset of the oldest message, and of the newest one. If all of them have room, the end is not below the top.
        fileprivate let top: CGFloat
        fileprivate let end: CGFloat

        /// - parameters:
        ///   - container: As SwiftUI gives it, already without the insets. This was measured on an iPad: with the insets taken off once more, a
        ///     long talk was never at its end.
        init(offset: CGFloat, container: CGSize, topInset: CGFloat, contentHeight: CGFloat) {
            room = Room(width: container.width, height: container.height, topInset: topInset, contentHeight: contentHeight)
            self.offset = offset
            top = -topInset
            end = contentHeight - container.height - topInset
            // A part of a line does not count.
            isAtEnd = offset >= end - 8
        }

        /// Without the offset, or the page would work at each point of a scroll.
        static func == (lhs: Place, rhs: Place) -> Bool {
            lhs.room == rhs.room && lhs.isAtEnd == rhs.isAtEnd
        }
    }

    enum Move: Equatable {
        case none
        case to(offset: CGFloat)
    }

    /// False while the person reads further up.
    private var isWanted = true
    /// How much of the talk was above the screen when the last scroll of the person ended, from 0 to 1. Nil if that was at the end.
    private var readPart: CGFloat?
    /// From a turn until the next touch. Its last steps can come later.
    private var isAfterTurn = false
    /// The answer to the last step. An older one must not move the page any more.
    private(set) var latest = Move.none

    /// The own new message must be on the screen, also if the person has read further up.
    mutating func didSend() {
        isWanted = true
        readPart = nil
        latest = .none
    }

    /// A finger is on the page, so an earlier turn has nothing more to say.
    mutating func willScroll() {
        isAfterTurn = false
        latest = .none
    }

    /// The finger has left the page, and it stands still.
    mutating func didScroll(isAtEnd: Bool, part: CGFloat) {
        isWanted = isAtEnd
        readPart = isAtEnd ? nil : part
        latest = .none
    }

    /// What the page must do now.
    mutating func move(from old: Place, to new: Place) -> Move {
        latest = next(from: old, to: new)
        return latest
    }

    private mutating func next(from old: Place, to new: Place) -> Move {
        if old.room == new.room {
            // VoiceOver can have moved the page. But during a turn iOS goes to the end by itself, and that is not the place of the person.
            isWanted = new.isAtEnd && readPart == nil
            return .none
        }
        let isTurn = old.room.width != new.room.width
        if isTurn { isAfterTurn = true }
        // All messages have room.
        guard new.end > new.top else { return .none }
        // Often iOS is there already, and then nothing may move the page.
        if isWanted { return abs(new.offset - new.end) < 1 ? .none : .to(offset: new.end) }
        // The keyboard or a new message below changes nothing for a person who reads further up.
        // The top inset grows also when the person pulls the page down to load it again.
        guard isTurn || isAfterTurn && old.room.topInset != new.room.topInset, let readPart else { return .none }
        return .to(offset: min(max(new.room.contentHeight * readPart + new.top, new.top), new.end))
    }
}

/// The page asks the scroll view of iOS itself, and never `ScrollViewProxy.scrollTo`. SwiftUI keeps such a wish and does it again at each turn
/// of an iPad. Beside the list of messages it then moved the talk to the side each time by the width of the list, until the page was empty.
extension UIScrollView {

    /// Only up or down. In the middle of a turn this view still has its old size, so the place comes from the numbers of the new one.
    /// - parameters:
    ///   - contentHeight: For which the place is right.
    /// - returns: False if the messages are not in this view yet, for example while the page opens.
    func make(_ move: TalkEnd.Move, contentHeight: CGFloat) -> Bool {
        guard case .to(let offset) = move else { return true }
        guard abs(contentSize.height - contentHeight) < 1 else { return false }
        contentOffset.y = offset
        return true
    }

    /// In the meantime a finger can have taken the page, and then it belongs to the person.
    var isHeld: Bool { isTracking || isDragging || isDecelerating }

    /// After a send, when nothing turns. If all messages have room, they stay where they are.
    func moveToEnd() {
        let end = contentSize.height + adjustedContentInset.bottom - bounds.height
        if end > -adjustedContentInset.top { contentOffset.y = end }
    }

    /// A finger on the page does the same: iOS lets nobody hold a talk beside the screen.
    func takeBackFromTheSide() {
        let side = -adjustedContentInset.left
        if abs(contentOffset.x - side) > 0.5 { contentOffset.x = side }
    }
}
