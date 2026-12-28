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

/// A long press on the back button shows the earlier pages, and the choice of one leaves at once: the system asks nobody, not even the action of
/// the button. So there is no such menu where a written answer could go away with it.
///
/// The system puts its menu into the button of the page below. This one does not take it.
final class BackButtonWithoutMenu: UIBarButtonItem {

    override var menu: UIMenu? {
        get { nil }
        set {}
    }

    static func make() -> BackButtonWithoutMenu {
        let button = BackButtonWithoutMenu(title: "", style: .plain, target: nil, action: nil)
        button.accessibilityLabel = String(localized: "Back", bundle: .core)
        return button
    }
}
