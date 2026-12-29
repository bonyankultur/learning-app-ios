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

import Combine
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

    /// Where the news of a page stands. In a talk the newest message is the last one.
    public enum NewsPlace {
        case beginning, end
    }

    private let newsPlace: NewsPlace
    private var appSubscription: AnyCancellable?
    private var newsSubscription: AnyCancellable?
    private let scrollView: () -> UIScrollView?
    private let news: () -> [String?]
    private let refresh: (@escaping () -> Void) -> Void
    private let hasFailed: () -> Bool
    /// Something new was there while the person read another part.
    private var hasMissedNews = false
    private var lastLoad = Clock.now
    /// Without a notice, for example if the person has turned them off, nothing tells the page that a message has come.
    private static let longestTrust: TimeInterval = 30
    private var runningLoad: (id: Foundation.UUID, startedAt: Date)?
    /// They came while a load was running. Its answer can be older than their news, so one more load follows for all of them.
    private var waitingForNextLoad: [(Bool) -> Void] = []
    /// What came onto the page without a notice of its own, for example two messages with the load for the first one. The notice for it can
    /// still come, and it stays silent then.
    private var newsWithoutNotice: [(news: String?, cameAt: Date)] = []
    private static let longestWayOfANotice: TimeInterval = 60
    /// With an open line, a notice is only some seconds later than the signal for the same message.
    private static let longestWayBehindTheLine: TimeInterval = 10
    private var isLineReady: () -> Bool = { false }
    /// The news that has been looked at.
    private var knownNews: [String?] = []
    private var loadsBeforeTheyShow = 0
    private let hasOneNoticeForEach: Bool
    /// A page can go away without an answer. Then the next load must not wait for ever.
    private static let longestLoad: TimeInterval = 10

    /// - parameters:
    ///   - newsPlace: Only a person who is there gets the news onto the page.
    ///   - scrollView: The scrolling part of the page.
    ///   - news: What the page shows now of the things that a notice tells about.
    ///   - hasOneNoticeForEach: True if each line of `news` has a notice of its own, like the messages of a talk. On other pages, one notice can
    ///     change more than one line.
    ///   - refresh: The same as "pull to refresh". Must not touch a text that the person writes.
    ///   - hasFailed: Whether the last refresh had no answer. The news is still missing then.
    public init(
        newsPlace: NewsPlace = .beginning,
        scrollView: @escaping () -> UIScrollView?,
        news: @escaping () -> [String?],
        hasOneNoticeForEach: Bool = false,
        refresh: @escaping (@escaping () -> Void) -> Void,
        hasFailed: @escaping () -> Bool = { false }
    ) {
        self.newsPlace = newsPlace
        self.scrollView = scrollView
        self.news = news
        self.hasOneNoticeForEach = hasOneNoticeForEach
        self.refresh = refresh
        self.hasFailed = hasFailed
    }

    /// The person has read another part and is where the news stands now.
    func personDidArrive() {
        if hasMissedNews || Clock.now.timeIntervalSince(lastLoad) > Self.longestTrust { load { _ in } }
    }

    /// For a page that has only appeared, or that does not know exactly where the person is.
    func personIsPerhapsBack() {
        if isNewsInView { personDidArrive() }
    }

    /// For a page that loads at news of others, and no notice waits for its answer.
    /// - parameters:
    ///   - isLineReady: True while the server also says each new message on the open line, see `Liveline`.
    func follow(_ news: AnyPublisher<Void, Never>, isLineReady: @escaping () -> Bool = { false }) {
        self.isLineReady = isLineReady
        newsSubscription = news.sink { [weak self] in self?.loadIfNewsIsInView() }
    }

    private func loadIfNewsIsInView() {
        if isNewsInView { load { _ in } } else { hasMissedNews = true }
    }

    /// New rows would move the others, and the finger would hit the wrong one.
    /// - parameters:
    ///   - answer: Gets false if the person has gone to another part of the page. The rows there must stay where they are.
    func waitForTheFinger(_ answer: @escaping (Bool) -> Void) {
        guard let scrollView = scrollView() else { return answer(false) }
        guard scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating else { return answer(isAtNews(scrollView)) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.waitForTheFinger(answer) }
    }

    /// - parameters:
    ///   - settleTime: The time from the answer of the server until the page shows it.
    ///   - completion: Gets false if there was no answer.
    private func load(settleTime: TimeInterval = 0.5, completion: @escaping (Bool) -> Void) {
        if let runningLoad, Clock.now.timeIntervalSince(runningLoad.startedAt) < Self.longestLoad {
            waitingForNextLoad.append(completion)
            return
        }
        let id = Foundation.UUID()
        runningLoad = (id, Clock.now)
        hasMissedNews = false
        lastLoad = Clock.now
        // What came in another way, for example after a pull, can be there for a long time. It is no news.
        if loadsBeforeTheyShow == 0 { knownNews = news() }
        loadsBeforeTheyShow += 1
        refresh { [weak self] in
            let hasAnswer = self?.hasFailed() == false
            if !hasAnswer { self?.hasMissedNews = true }
            completion(hasAnswer)
            DispatchQueue.main.asyncAfter(deadline: .now() + settleTime) {
                self?.takeNews()
                self?.loadsBeforeTheyShow -= 1
            }
            self?.loadDidEnd(id)
        }
    }

    private func loadDidEnd(_ id: Foundation.UUID) {
        // A late answer of a load that nobody waits for any more.
        guard runningLoad?.id == id else { return }
        runningLoad = nil
        guard !waitingForNextLoad.isEmpty else { return }
        let waiting = waitingForNextLoad
        waitingForNextLoad = []
        let tellAll = { (hasAnswer: Bool) in waiting.forEach { $0(hasAnswer) } }
        guard isNewsInView else {
            hasMissedNews = true
            return tellAll(false)
        }
        load(completion: tellAll)
    }

    /// - parameters:
    ///   - timeout: Without an answer after this time the notice shows as usual.
    ///   - settleTime: The time from the answer of the server until the page shows it.
    ///   - secondLookTime: A message can be a moment later than its notice. The notice does not wait for this second look.
    ///   - completion: Gets true only if the person can see something new. It is called once.
    func showNews(
        timeout: TimeInterval = 5,
        settleTime: TimeInterval = 0.5,
        secondLookTime: TimeInterval = 2,
        completion: @escaping (Bool) -> Void
    ) {
        // Somebody who reads another part keeps the place, and gets the notice.
        guard isNewsInView else {
            hasMissedNews = true
            return completion(false)
        }
        if hasLineBroughtNews, useNewsForNotice() { return completion(true) }
        var waiting: ((Bool) -> Void)? = completion
        let finish = { (isShown: Bool) in
            waiting?(isShown)
            waiting = nil
        }
        load(settleTime: settleTime) { hasAnswer in
            // The page can show what an earlier load has brought. That says nothing about this notice.
            guard hasAnswer else { return finish(false) }
            DispatchQueue.main.asyncAfter(deadline: .now() + settleTime) {
                // The notice shows already.
                guard waiting != nil else { return }
                let isShown = self.isNewsInView && self.useNewsForNotice()
                finish(isShown)
                if !isShown, self.newsPlace == .end { self.lookAgain(after: secondLookTime) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { finish(false) }
    }

    /// The signal of the line has loaded the message already. One more load for its notice would bring nothing.
    private var hasLineBroughtNews: Bool {
        guard isLineReady(), !hasMissedNews, loadsBeforeTheyShow == 0, let newest = newsWithoutNotice.last else { return false }
        return Clock.now.timeIntervalSince(newest.cameAt) < Self.longestWayBehindTheLine
    }

    private func lookAgain(after time: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in
            self?.loadIfNewsIsInView()
        }
    }

    /// Each notice needs news of its own. If two came and the page has only one new message, the second notice must show.
    private func useNewsForNotice() -> Bool {
        takeNews()
        guard !newsWithoutNotice.isEmpty else { return false }
        if hasOneNoticeForEach { newsWithoutNotice.removeFirst() } else { newsWithoutNotice = [] }
        return true
    }

    private func takeNews() {
        // Something that has gone from the page is no news.
        var known = knownNews
        let new = news().filter { one in
            guard let index = known.firstIndex(of: one) else { return true }
            known.remove(at: index)
            return false
        }
        knownNews = news()
        newsWithoutNotice = newsWithoutNotice.filter { Clock.now.timeIntervalSince($0.cameAt) < Self.longestWayOfANotice }
        newsWithoutNotice += new.map { (news: $0, cameAt: Clock.now) }
    }

    /// For a page on which the person waits for an answer. What came while the app was away has shown its notice already.
    func showNewsWhenTheAppComesBack() {
        appSubscription = NotificationCenter.default
            .publisher(for: UIApplication.willEnterForegroundNotification)
            // The network of the phone is often not there yet in the first moment.
            .delay(for: .seconds(1), scheduler: DispatchQueue.main)
            // This is no notice. One for the same message can still come.
            .sink { [weak self] _ in self?.loadIfNewsIsInView() }
    }

    var isNewsInView: Bool {
        // A closed drawer has a page in it too, but nobody can see that.
        guard let scrollView = scrollView(), scrollView.window != nil, scrollView.bounds.height > 100 else { return false }
        return isAtNews(scrollView)
    }

    private func isAtNews(_ scrollView: UIScrollView) -> Bool {
        let insets = scrollView.adjustedContentInset
        switch newsPlace {
        case .beginning: return scrollView.contentOffset.y + insets.top <= 20
        case .end: return scrollView.contentOffset.y + scrollView.bounds.height - insets.bottom >= scrollView.contentSize.height - 20
        }
    }
}
