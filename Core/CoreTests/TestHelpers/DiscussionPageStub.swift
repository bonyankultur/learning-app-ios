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

@testable import Core
import UIKit

/// The page of a discussion with a web page that gives the answer of the test. Put it in a tab that is not chosen: on the screen, the real
/// web page would load too.
enum DiscussionPageStub {

    final class WebView: CoreWebView {
        var answer: Bool? = false
        /// Then the answer does not come before `giveAnswer`.
        var isSlow = false
        private var waiting: [(Bool?) -> Void] = []

        override func askForUnsentText(timeout: TimeInterval, completion: @escaping (Bool?) -> Void) {
            if isSlow { waiting.append(completion) } else { completion(answer) }
        }

        func giveAnswer() {
            let waiting = waiting
            self.waiting = []
            waiting.forEach { $0(answer) }
        }
    }

    /// The web page is not in the view of SwiftUI: that gives a warning, and at the first one XCTest stops the main thread for six seconds.
    private final class Page: CoreHostingController<EmbeddedWebPageContainerScreen> {
        let webView = WebView()
        private lazy var pageView: UIView = {
            let view = UIView()
            view.addSubview(webView)
            return view
        }()

        override var viewIfLoaded: UIView? { pageView }
    }

    /// The person writes there an answer, and then looks at another tab.
    static func openInTab(of window: UIWindow, env: AppEnvironment, isSlow: Bool = false) -> (tabs: UIViewController, webView: WebView) {
        let discussion = make(env: env)
        discussion.webView.answer = true
        discussion.webView.isSlow = isSlow
        let tabs = UITabBarController()
        tabs.viewControllers = [UIViewController(), UINavigationController(rootViewController: discussion.page)]
        window.rootViewController = tabs
        return (tabs, discussion.webView)
    }

    static func make(env: AppEnvironment, isForm: Bool = false) -> (page: UIViewController, webView: WebView) {
        let viewModel = EmbeddedWebPageContainerViewModel(
            context: .group("42"),
            webPageModel: isForm
                ? DiscussionEditWebViewModel(discussionId: "7", isAnnouncement: false, router: env.router)
                : DiscussionDetailsWebViewModel(discussionId: "7", isAnnouncement: false),
            env: env
        )
        let page = Page(EmbeddedWebPageContainerScreen(viewModel: viewModel, isPullToRefreshEnabled: false), env: env)
        return (page, page.webView)
    }
}
