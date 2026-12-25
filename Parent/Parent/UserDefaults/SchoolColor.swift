//
// This file is part of Canvas.
// Copyright (C) 2016-present  Instructure, Inc.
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
import Core

/// The one colour of all that a parent can tap or has chosen: the school's own, from the server's theme.
enum SchoolColor {

    static var tappable: UIColor { Brand.shared.primary }

    /// A picture or a number on `tappable`. In dark mode the school's colour is lighter, and the theme's own text colour can be too
    /// weak on it.
    static var onTappable: UIColor {
        let readable: (UIColor, UIColor) -> UIColor = { text, ground in
            if text.contrast(against: ground) >= 4.5 { return text }
            return UIColor.white.contrast(against: ground) > UIColor.black.contrast(against: ground) ? .white : .black
        }
        let text = Brand.shared.buttonPrimaryText
        return UIColor.getColor(
            dark: readable(text.variantForDarkMode, tappable.variantForDarkMode),
            light: readable(text.variantForLightMode, tappable.variantForLightMode)
        )
    }
}
