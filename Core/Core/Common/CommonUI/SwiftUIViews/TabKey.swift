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

import SwiftUI

extension View {

    /// For a field that grows with its text. The system writes a Tab character into it, but it looks like a field with one line, and nobody comes
    /// out of it with the key. A text that is pasted keeps its Tab characters.
    /// - parameter move: False for Shift-Tab, which goes back.
    public func onTabKey(_ move: @escaping (_ isForward: Bool) -> Void) -> some View {
        // Some keyboards have a character of its own for Shift-Tab.
        let backTab = KeyEquivalent("\u{19}")
        return onKeyPress(keys: [.tab, backTab]) { press in
            // With another key it belongs to the system. Control-Tab is the way out of a field for a person who has only a keyboard.
            guard press.modifiers.subtracting([.shift, .capsLock]).isEmpty else { return .ignored }
            move(press.key != backTab && !press.modifiers.contains(.shift))
            return .handled
        }
    }
}
