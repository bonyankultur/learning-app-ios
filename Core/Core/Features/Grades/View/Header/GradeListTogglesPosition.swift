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

/// Tells if the toggles above the list are still on the screen. The card at the top shows another text when they are not.
struct GradeListTogglesPosition {
    /// The top of the toggles before the person scrolled.
    let originalTop: CGFloat
    /// Nil until the first layout.
    let top: CGFloat?
    /// Zero until the first layout.
    let height: CGFloat

    /// Before the first layout nobody has scrolled, so they are at their place.
    var isOnScreen: Bool {
        guard let top, height > 0 else { return true }
        return top > originalTop - height
    }
}
