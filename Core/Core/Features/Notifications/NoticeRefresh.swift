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

private var noticeRefreshKey: UInt8 = 0

extension UIViewController {

    /// A page has this if it can get the news of a notice by itself. For all other pages the notice shows as usual.
    public var noticeRefresh: NoticeRefresh? {
        get { objc_getAssociatedObject(self, &noticeRefreshKey) as? NoticeRefresh }
        set { objc_setAssociatedObject(self, &noticeRefreshKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    /// Finds the open page of a notice. A page often lies in another one, and only the outer one knows its address.
    func noticeRefresh(where isPageOfNotice: (URL) -> Bool) -> NoticeRefresh? {
        pagesOnScreen
            .first { $0.openedAddress.map(isPageOfNotice) == true }?
            .pagesOnScreen
            .compactMap { $0.noticeRefresh }
            .first
    }

    /// For a page that is one web page.
    public func refreshWebPageForNotices() {
        var loads = 0
        let findWebView: () -> CoreWebView? = { [weak self] in
            self?.viewIfLoaded?.findAllSubviews(ofType: CoreWebView.self).first
        }
        noticeRefresh = NoticeRefresh(
            scrollView: { findWebView()?.scrollView },
            // What stands in a web page is not known here. It is new if it was loaded again.
            news: { ["\(loads)"] },
            refresh: { completion in
                guard let webView = findWebView() else { return completion() }
                webView.reloadUnlessInUse { isLoaded in
                    if isLoaded { loads += 1 }
                    completion()
                }
            }
        )
    }
}

/// Gets the news of a notice onto the page that is already open. Only then may the notice stay silent.
public final class NoticeRefresh {
    private let scrollView: () -> UIScrollView?
    private let news: () -> [String?]
    private let refresh: (@escaping () -> Void) -> Void

    /// - parameters:
    ///   - scrollView: The scrolling part of the page. The news stands where it begins.
    ///   - news: What the page shows now of the things that a notice tells about.
    ///   - refresh: The same as "pull to refresh". Must not touch a text that the person writes.
    public init(
        scrollView: @escaping () -> UIScrollView?,
        news: @escaping () -> [String?],
        refresh: @escaping (@escaping () -> Void) -> Void
    ) {
        self.scrollView = scrollView
        self.news = news
        self.refresh = refresh
    }

    /// - parameters:
    ///   - timeout: Without an answer after this time the notice shows as usual.
    ///   - settleTime: The time from the answer of the server until the page shows it.
    ///   - completion: Gets true only if the person can see something new. It is called once.
    func showNews(timeout: TimeInterval = 5, settleTime: TimeInterval = 0.5, completion: @escaping (Bool) -> Void) {
        // Somebody who reads further down keeps the place, and gets the notice.
        guard isBeginningInView else { return completion(false) }
        let before = news()
        var waiting: ((Bool) -> Void)? = completion
        let finish = { (isShown: Bool) in
            waiting?(isShown)
            waiting = nil
        }
        refresh {
            DispatchQueue.main.asyncAfter(deadline: .now() + settleTime) {
                finish(self.isBeginningInView && self.news() != before)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { finish(false) }
    }

    private var isBeginningInView: Bool {
        // A closed drawer has a page in it too, but nobody can see that.
        guard let scrollView = scrollView(), scrollView.window != nil, scrollView.bounds.height > 100 else { return false }
        return scrollView.contentOffset.y + scrollView.adjustedContentInset.top <= 20
    }
}
