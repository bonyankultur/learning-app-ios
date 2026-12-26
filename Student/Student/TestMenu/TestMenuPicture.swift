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
import SafariServices
import UIKit
import WebKit

/// The page as it was before the test menu came over it. The picture stays in memory, and it goes away with the menu. From the side
/// menu it is taken when that has closed, and the round button of a child's view has kept its place in the meantime.
///
/// It must never show a login. So there is no picture of the start page and the login page, and none while a password field is on
/// the screen. If the app cannot know that, there is no picture either.
enum TestMenuPicture {

    /// Looks also in the frames of the page. A frame from another server does not let the app look, so that counts as a password.
    private static let hasPasswordField = """
    (function hasPassword(page) {
        if (page.querySelector('input[type=password]')) { return true }
        return Array.from(page.querySelectorAll('iframe, frame')).some(function (frame) {
            try { return hasPassword(frame.contentDocument) } catch (error) { return true }
        })
    })(document)
    """

    static func take(of window: UIWindow, completion: @escaping (UIImage?) -> Void) {
        guard isAllowed(in: window) else { return completion(nil) }
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        var webViews = window.visibleViews.compactMap { $0 as? WKWebView }
        guard !webViews.isEmpty else { return completion(picture) }

        var isWaiting = true
        let finish: (UIImage?) -> Void = { picture in
            guard isWaiting else { return }
            isWaiting = false
            completion(picture)
        }
        for webView in webViews {
            webView.evaluateJavaScript(hasPasswordField) { answer, _ in
                guard answer as? Bool == false else { return finish(nil) }
                webViews.removeAll { $0 === webView }
                if webViews.isEmpty { finish(picture) }
            }
        }
        // A web page that hangs gives no answer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { finish(nil) }
    }

    /// Everything that the app knows without asking a web page.
    static func isAllowed(in window: UIWindow) -> Bool {
        guard let root = window.rootViewController, !(root is LoginNavigationController) else { return false }
        let pages = root.withPresentedPages.flatMap(\.withPagesInside)
        guard !pages.contains(where: { $0 is LoginWebViewController || $0 is SFSafariViewController }) else { return false }
        return !window.visibleViews.contains { ($0 as? UITextInputTraits)?.isSecureTextEntry == true || $0 is PrivatePageMarkView }
    }
}

private extension UIViewController {

    var withPagesInside: [UIViewController] {
        [self] + children.flatMap(\.withPagesInside)
    }
}

private extension UIView {

    var visibleViews: [UIView] {
        guard !isHidden, alpha > 0 else { return [] }
        return [self] + subviews.flatMap(\.visibleViews)
    }
}

#endif
