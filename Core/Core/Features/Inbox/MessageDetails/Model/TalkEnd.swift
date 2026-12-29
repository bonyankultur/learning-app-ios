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
    /// From a turn until the page stands still. Its last steps can come later.
    private var isAfterTurn = false
    /// From each change of the room until the page stands still, for example while the keyboard comes. iOS moves the page then too, and that
    /// never says where the person wants to be.
    private var isSettling = false
    private var isTouched = false
    private var isAway = false
    /// How many times the person has come back to the newest message.
    private(set) var arrivals = 0
    /// The page waits after each one, and then asks `didSettle(at:)`.
    private(set) var roomChanges = 0
    /// The answer to the last step. An older one must not move the page any more.
    private(set) var latest = Move.none

    /// The own new message must be on the screen, also if the person has read further up.
    mutating func didSend() {
        isWanted = true
        readPart = nil
        latest = .none
        arrive()
    }

    private mutating func arrive() {
        guard isAway else { return }
        isAway = false
        arrivals += 1
    }

    /// A finger is on the page, so an earlier turn has nothing more to say.
    mutating func willScroll() {
        isTouched = true
        isSettling = false
        isAfterTurn = false
        latest = .none
    }

    /// Also after a tap that has not moved the page.
    mutating func didStop() {
        isTouched = false
    }

    /// Nothing has changed for some time. If iOS has moved the page without a step, this puts it right.
    mutating func didSettle(at place: Place) -> Move {
        guard isSettling else { return .none }
        let isTurn = isAfterTurn
        isSettling = false
        isAfterTurn = false
        return rest(in: place, isTurn: isTurn)
    }

    /// The finger has left the page, and it stands still.
    mutating func didScroll(isAtEnd: Bool, part: CGFloat) {
        isWanted = isAtEnd
        readPart = isAtEnd ? nil : part
        latest = .none
        if isAtEnd { arrive() } else { isAway = true }
    }

    /// What the page must do now.
    mutating func move(from old: Place, to new: Place) -> Move {
        latest = next(from: old, to: new)
        return latest
    }

    private mutating func next(from old: Place, to new: Place) -> Move {
        if old.room == new.room {
            if isSettling { return isWanted && !new.isAtEnd ? rest(in: new, isTurn: false) : .none }
            // VoiceOver or a tap on the clock can have moved the page.
            isWanted = new.isAtEnd && readPart == nil
            if !isWanted {
                isAway = true
            } else if !isTouched {
                // Under a finger the page must not get new rows. `didScroll` comes when it stands still.
                arrive()
            }
            return .none
        }
        roomChanges += 1
        isSettling = !isTouched
        let isTurn = old.room.width != new.room.width
        if isTurn { isAfterTurn = true }
        // The top inset grows also when the person pulls the page down to load it again.
        return rest(in: new, isTurn: isTurn || isAfterTurn && old.room.topInset != new.room.topInset)
    }

    private func rest(in place: Place, isTurn: Bool) -> Move {
        // All messages have room.
        guard place.end > place.top else { return .none }
        // Often iOS is there already, and then nothing may move the page.
        if isWanted { return abs(place.offset - place.end) < 1 ? .none : .to(offset: place.end) }
        // The keyboard or a new message below changes nothing for a person who reads further up.
        guard isTurn, let readPart else { return .none }
        return .to(offset: min(max(place.room.contentHeight * readPart + place.top, place.top), place.end))
    }
}

/// The page asks the scroll view of iOS itself, and never `ScrollViewProxy.scrollTo`. SwiftUI keeps such a wish and does it again at each turn
/// of an iPad. Beside the list of messages it then moved the talk to the side each time by the width of the list, until the page was empty.
extension UIScrollView {

    /// The numbers of iOS itself. In the middle of a turn they are still the old ones, so this is only for a page that stands still.
    var placeInTalk: TalkEnd.Place {
        let insets = adjustedContentInset
        return .init(
            offset: contentOffset.y,
            container: CGSize(width: bounds.width - insets.left - insets.right, height: bounds.height - insets.top - insets.bottom),
            topInset: insets.top,
            contentHeight: contentSize.height
        )
    }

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
