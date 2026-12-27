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

import Core
import Foundation
import UIKit

extension UIViewController {

    /// True while the animation that closes this page still runs. What is shown on it then goes away with it, and nobody can read it.
    var isClosing: Bool {
        sequence(first: self, next: \.parent).contains { $0.isBeingDismissed || $0.isMovingFromParent }
    }
}

extension AppEnvironment {

    /// For an error whose own page is gone. It waits until the page on top stays, and until the person has answered a question or closed a menu.
    /// Over a question, the line could cover one of its buttons. On a menu, it would go away with it.
    /// - parameter line: Asked at the last moment, because another person can log in meanwhile.
    func showLineOnTopPage(_ line: @escaping () -> String, triesLeft: Int = 10) {
        guard let top = topViewController else { return }
        // The system has no public name for the page of an open menu.
        let isMenu = String(describing: type(of: top)).contains("ContextMenu")
        let isQuestion = top is UIAlertController || isMenu
        guard isQuestion || (top.isClosing && triesLeft > 0) else {
            return top.snackBarOnScreen().showSnack(line(), seconds: 6)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
            showLineOnTopPage(line, triesLeft: isQuestion ? triesLeft : triesLeft - 1)
        }
    }
}
