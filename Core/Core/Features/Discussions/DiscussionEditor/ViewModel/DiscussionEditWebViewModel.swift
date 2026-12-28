//
// This file is part of Canvas.
// Copyright (C) 2025-present  Instructure, Inc.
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
import WebKit

public struct DiscussionEditWebViewModel: EmbeddedWebPageViewModel {
    public let urlPathComponent: String
    public let navigationBarTitle: String
    public let queryItems: [URLQueryItem] = []
    private let router: Router

    public init(
        discussionId: String,
        isAnnouncement: Bool,
        router: Router
    ) {
        self.router = router
        urlPathComponent = "/discussion_topics/\(discussionId)/edit"
        navigationBarTitle = isAnnouncement ? String(localized: "Edit Announcement", bundle: .core)
                                            : String(localized: "Edit Discussion", bundle: .core)
    }

    public func leadingNavigationButton(host: UIViewController) -> AUI.NavigationBarButton? {
        let isBackgroundContextColor = if #available(iOS 26, *) { false } else { true }

        return .cancel(isBackgroundContextColor: isBackgroundContextColor) { [router] in
            CloseQuestion.askIfWritten(in: host, router: router) { close(host) }
        }
    }

    /// Canvas shows the discussion after a change is saved. The page has done its work then.
    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
        guard let url = webView.url, let topicID = url.discussionTopicId, let host = webView.viewController else { return }
        if let context = Context(url: url) { GetDiscussionTopic(context: context, topicID: topicID).fetch() }
        close(host)
    }

    /// A link opens the page on top of another one, and the menu of a discussion opens it over everything.
    private func close(_ host: UIViewController) {
        let pages = host.navigationController?.viewControllers ?? []
        guard pages.count > 1, pages.first !== host else { return router.dismiss(host) }
        // The question would stay over the page below.
        if let question = host.presentedViewController as? UIAlertController { question.dismiss(animated: false) }
        router.pop(from: host)
    }
}
