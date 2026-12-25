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

/// The colour of one child. It stands in one place only: the button with the child's name on the first page. Anywhere else it
/// would look like a thing that one can tap, see `SchoolColor`.
enum ColorScheme: String, CaseIterable {
    case observeeGreen, observeeBlue, observeePurple, observeePink, observeeRed, observeeOrange

    /// Calm tones, dark enough for white text in light mode and light enough for dark text in dark mode.
    /// Red, orange and green say a status in this app, so a child gets a slate blue instead of them.
    var color: UIColor {
        // These colours are in the parent building block, not in the app that holds it.
        UIColor(named: rawValue, in: .parent, compatibleWith: nil) ?? .textInfo
    }

    private static let CurrentIndexKey = "current__color_index"
    private static var currentIndex: Int {
        get { UserDefaults.standard.integer(forKey: CurrentIndexKey) }
        set { UserDefaults.standard.set(newValue, forKey: CurrentIndexKey) }
    }

    private static let DictionaryKey = "color_scheme_dictionary"
    private static var dictionary: [String: Int]? {
        get { AppEnvironment.shared.userDefaults?.parentColorScheme }
        set { AppEnvironment.shared.userDefaults?.parentColorScheme = newValue }
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: CurrentIndexKey)
        AppEnvironment.shared.userDefaults?.parentColorScheme = nil
    }

    static func observee(_ studentID: String) -> ColorScheme {
        if let scheme = dictionary?[studentID].flatMap({ allCases[$0 % allCases.count] }) {
            return scheme
        }
        var mapping = dictionary ?? [:]
        currentIndex = (currentIndex + 1) % allCases.count
        mapping[studentID] = currentIndex
        dictionary = mapping
        return allCases[currentIndex]
    }
}
