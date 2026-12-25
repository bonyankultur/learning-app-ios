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

#if TEST_MENU

import Core
import UIKit

/// A tool for the owner's own test versions: change the person, or report a fault. It opens when the phone is shaken, and from the
/// last row of the side menu.
///
/// Everything of it is behind `TEST_MENU`, which the project never sets. Only the build of a test version adds it. So its texts are
/// written here in Swedish and not in the string files, because those are in every app.
enum TestMenu {

    /// scripts/check-independence.py looks for this in the finished app. Swift hides a text of up to 15 letters in the code, so it
    /// must stay longer than that.
    static let sign = "TestMenu.onlyInTheOwnersTestVersions"

    private static var isOpening = false

    /// Call it at the start of the app.
    static func start(env: AppEnvironment) {
        ActAsUserWindow.openTestMenu = { open(env: env) }
    }

    static func open(env: AppEnvironment) {
        guard !isOpening, let window = env.window, let root = window.rootViewController, canOpen(over: root) else { return }
        isOpening = true
        TestMenuPicture.take(of: window) { picture in
            isOpening = false
            // While the picture was made, the page can have changed.
            guard window.rootViewController === root, canOpen(over: root), let top = env.topViewController else { return }
            top.present(TestMenuController(picture: picture, env: env), animated: true)
        }
    }

    /// Not over itself, and not while a person logs in: the page of that person comes a moment later and would close it.
    static func canOpen(over root: UIViewController) -> Bool {
        let pages = root.withPresentedPages
        let isLoggingIn = root is LoadingViewController || (root as? UINavigationController)?.topViewController is LoadingViewController
        return !isLoggingIn && !pages.contains { $0 is TestMenuController || $0.isBeingPresented || $0.isBeingDismissed }
    }
}

final class TestMenuController: UINavigationController {

    convenience init(picture: UIImage?, env: AppEnvironment) {
        self.init(rootViewController: CoreHostingController(TestMenuScreen(picture: picture), env: env))
        navigationBar.useModalStyle()
    }
}

extension UIViewController {

    /// This page, and all sheets and messages over it.
    var withPresentedPages: [UIViewController] {
        Array(sequence(first: self) { $0.presentedViewController })
    }
}

#endif
