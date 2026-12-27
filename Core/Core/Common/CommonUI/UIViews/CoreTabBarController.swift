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

/// On an iPad the tabs stand at the top. Inside a class they would take a whole row above both columns, so they go away there. A narrow window
/// and a phone have them at the bottom, and they stay.
///
/// This is the only place that shows and hides the tabs. It does not switch them on and off: it looks where the person is, again after each
/// change of the page, the tab and the window. So nobody can stay without tabs because one way out of a class was forgotten.
open class CoreTabBarController: UITabBarController {

    var isPad = UIDevice.current.userInterfaceIdiom == .pad

    /// A page that needs the place of the tabs for itself, for example for a button at the bottom.
    var pageHidesTabs = false {
        didSet { updateTabs(animated: false) }
    }

    private var isInWideClass: Bool {
        isPad
            && traitCollection.horizontalSizeClass == .regular
            && (selectedViewController as? DashboardContainerViewController)?.isPageOpen == true
    }

    open override func viewDidLoad() {
        super.viewDidLoad()
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (self: CoreTabBarController, _) in
            self.updateTabs(animated: false)
        }
    }

    /// Another tab is on the screen, or a page over the tabs has closed. No other call tells of each of them.
    open override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateTabs(animated: false)
    }

    func updateTabs(animated: Bool) {
        let isHidden = pageHidesTabs || isInWideClass
        guard isTabBarHidden != isHidden else { return }
        setTabBarHidden(isHidden, animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }
}
