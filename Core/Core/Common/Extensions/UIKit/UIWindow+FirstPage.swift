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

extension UIWindow {

    /// From the page that loads to the first page of a person. A calm change: the ground of a page that turns would be black.
    /// - parameter reducesMotion: Then the page is there at once.
    public func showFirstPage(
        _ page: UIViewController,
        reducesMotion: Bool = UIAccessibility.isReduceMotionEnabled,
        completion: @escaping () -> Void
    ) {
        let show = { self.rootViewController = page }
        guard !reducesMotion else {
            show()
            return completion()
        }
        UIView.transition(with: self, duration: 0.25, options: .transitionCrossDissolve) {
            // Else the parts of the page would move to their places while it fades in.
            UIView.performWithoutAnimation(show)
        } completion: { _ in
            completion()
        }
    }
}
