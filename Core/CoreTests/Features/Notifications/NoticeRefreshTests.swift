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
import Combine
import TestsFoundation
import XCTest

final class NoticeRefreshTests: XCTestCase {

    private static let testData = (
        old: ["some news"],
        new: ["other news", "some news"]
    )
    private lazy var testData = Self.testData

    private var window: UIWindow!
    private var scrollView: UIScrollView!
    private var news: [String]!
    private var refreshCount: Int!

    override func setUp() {
        super.setUp()
        window = UIWindow.inTestScene(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        scrollView = UIScrollView(frame: window.bounds)
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.contentSize = CGSize(width: 300, height: 2000)
        window.addSubview(scrollView)
        news = testData.old
        refreshCount = 0
    }

    override func tearDown() {
        window = nil
        scrollView = nil
        news = nil
        refreshCount = nil
        super.tearDown()
    }

    func test_showNews_whenRefreshBringsSomething_shouldBeTrue() {
        XCTAssertEqual(showNews(newsAfterRefresh: testData.new), true)
        XCTAssertEqual(refreshCount, 1)
    }

    func test_showNews_whenRefreshBringsNothing_shouldBeFalse() {
        XCTAssertEqual(showNews(newsAfterRefresh: testData.old), false)
        XCTAssertEqual(refreshCount, 1)
    }

    func test_showNews_whenServerDoesNotAnswer_shouldBeFalse() {
        XCTAssertEqual(showNews(newsAfterRefresh: nil), false)
        XCTAssertEqual(refreshCount, 1)
    }

    func test_showNews_whenPersonReadsFurtherDown_shouldLeaveThePageAlone() {
        scrollView.contentOffset.y = 500

        XCTAssertEqual(showNews(newsAfterRefresh: testData.new), false)
        XCTAssertEqual(refreshCount, 0)
        XCTAssertEqual(scrollView.contentOffset.y, 500)
    }

    func test_showNews_whenNobodyCanSeeThePage_shouldBeFalse() {
        // WHEN it lies in a closed drawer
        scrollView.frame.size.height = 2
        // THEN
        XCTAssertEqual(showNews(newsAfterRefresh: testData.new), false)

        // WHEN it is not on the screen
        scrollView.frame.size.height = 600
        scrollView.removeFromSuperview()
        // THEN
        XCTAssertEqual(showNews(newsAfterRefresh: testData.new), false)
        XCTAssertEqual(refreshCount, 0)
    }

    func test_showNews_whenSomethingHasOnlyGone_shouldBeFalse() {
        news = ["other news", "some news"]

        XCTAssertEqual(showNews(newsAfterRefresh: ["some news"]), false)
    }

    // MARK: - Many notices

    func test_showNews_whenManyComeTogether_shouldLoadOnceMoreForAll() {
        var completions: [() -> Void] = []
        var answers: [Bool] = []
        let testee = NoticeRefresh(
            scrollView: { [weak self] in self?.scrollView },
            news: { [weak self] in self?.news ?? [] },
            hasOneNoticeForEach: true,
            refresh: { completions.append($0) }
        )

        // WHEN 20 come during the first load
        (1...20).forEach { _ in testee.showNews(settleTime: 0) { answers.append($0) } }
        // THEN
        XCTAssertEqual(completions.count, 1)

        // WHEN the first load brings only the first message
        news = testData.new
        completions[0]()
        // THEN
        XCTAssertEqual(completions.count, 2)

        // WHEN the second one brings the others
        news = (3...20).map { "news \($0)" } + ["newest news"] + testData.new
        completions[1]()
        waitUntil(5) { answers.count == 20 }
        // THEN
        XCTAssertEqual(answers, Array(repeating: true, count: 20))
        XCTAssertEqual(completions.count, 2)
    }

    func test_showNews_whenTheSecondLoadFails_shouldShowTheSecondNotice() {
        XCTAssertEqual(answersOfTwoNotices(afterFirst: testData.new, afterSecond: testData.new, secondFails: true), [true, false])
    }

    func test_showNews_whenTheSecondLoadBringsNothing_shouldShowTheSecondNotice() {
        XCTAssertEqual(answersOfTwoNotices(afterFirst: testData.new, afterSecond: testData.new), [true, false])
    }

    func test_showNews_whenTheFirstLoadHasBroughtBoth_shouldKeepBothSilent() {
        let both = ["newest news"] + testData.new
        XCTAssertEqual(answersOfTwoNotices(afterFirst: both, afterSecond: both), [true, true])
    }

    // MARK: - News without a notice of its own

    func test_showNews_whenTheLoadForAnEarlierNoticeHasBroughtTheMessage_shouldBeSilent() {
        Clock.mockNow(Date())
        defer { Clock.reset() }
        var hasFailed = false
        let testee = makeRefresh(newsAfterRefresh: ["newest news"] + testData.new, hasOneNoticeForEach: true) { hasFailed }

        // WHEN two messages come with the load for the first one
        XCTAssertEqual(answer(of: testee), true)
        // and the load for the second notice fails
        hasFailed = true
        // THEN
        XCTAssertEqual(answer(of: testee), false)

        // WHEN it has an answer
        hasFailed = false
        // THEN
        XCTAssertEqual(answer(of: testee), true)

        // WHEN one more notice comes
        // THEN no message is left for it
        XCTAssertEqual(answer(of: testee), false)
    }

    func test_showNews_whenTheMessageIsOnThePageForLong_shouldShowTheNotice() {
        Clock.mockNow(Date())
        defer { Clock.reset() }
        let testee = makeRefresh(newsAfterRefresh: ["newest news"] + testData.new, hasOneNoticeForEach: true)
        XCTAssertEqual(answer(of: testee), true)

        Clock.mockNow(Clock.now.addingTimeInterval(61))

        XCTAssertEqual(answer(of: testee), false)
    }

    func test_showNews_whenOneChangeAltersManyLinesOfAPage_shouldCountItOnce() {
        let testee = makeRefresh(newsAfterRefresh: ["some new name", "some new date"])

        XCTAssertEqual(answer(of: testee), true)
        XCTAssertEqual(answer(of: testee), false)
    }

    func test_showNews_whenALoadWithoutANoticeHasBroughtTheMessage_shouldBeSilent() {
        scrollView.contentOffset.y = 1400
        let testee = makeRefresh(newsAfterRefresh: testData.new, newsPlace: .end, hasOneNoticeForEach: true)
        testee.showNewsWhenTheAppComesBack()

        // WHEN
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        waitUntil(5) { refreshCount == 1 }
        RunLoop.main.run(until: Date() + 0.7)
        // THEN
        XCTAssertEqual(answer(of: testee), true)
    }

    func test_showNews_whenTheLineHasBroughtTheMessage_shouldBeSilentWithoutALoad() {
        Clock.mockNow(Date())
        defer { Clock.reset() }
        let line = PassthroughSubject<Void, Never>()
        var isLineReady = true
        let testee = makeRefresh(newsAfterRefresh: testData.new, hasOneNoticeForEach: true)
        testee.follow(line.eraseToAnyPublisher(), isLineReady: { isLineReady })

        // WHEN the signal comes, and then the notice for the same message
        line.send()
        RunLoop.main.run(until: Date() + 0.7)
        XCTAssertEqual(refreshCount, 1)
        XCTAssertEqual(answer(of: testee), true)
        // THEN
        XCTAssertEqual(refreshCount, 1)

        // WHEN a notice comes without a signal before it
        XCTAssertEqual(answer(of: testee), false)
        // THEN
        XCTAssertEqual(refreshCount, 2)

        // WHEN the line has ended since the signal
        news = testData.old
        line.send()
        RunLoop.main.run(until: Date() + 0.7)
        isLineReady = false
        XCTAssertEqual(answer(of: testee), true)
        // THEN
        XCTAssertEqual(refreshCount, 4)
    }

    func test_follow_whenThereAre20SignalsInASecond_shouldLoadTwice() {
        var completions: [() -> Void] = []
        let line = PassthroughSubject<Void, Never>()
        let testee = NoticeRefresh(
            scrollView: { [weak self] in self?.scrollView },
            news: { [weak self] in self?.news ?? [] },
            refresh: { completions.append($0) }
        )
        testee.follow(line.eraseToAnyPublisher())

        (1...20).forEach { _ in line.send() }
        XCTAssertEqual(completions.count, 1)
        completions[0]()
        XCTAssertEqual(completions.count, 2)
        completions[1]()

        XCTAssertEqual(completions.count, 2)
    }

    func test_showNews_whenAPullHasBroughtTheMessage_shouldNotTakeItForItsOwn() {
        let testee = makeRefresh(newsAfterRefresh: testData.new, hasOneNoticeForEach: true)

        // It can be there for hours
        news = testData.new

        XCTAssertEqual(answer(of: testee), false)
    }

    func test_showNews_whenThePersonGoesAwayDuringALoad_shouldNotLoadAgainBeforeTheyAreBack() {
        var completions: [() -> Void] = []
        let testee = NoticeRefresh(
            scrollView: { [weak self] in self?.scrollView },
            news: { [weak self] in self?.news ?? [] },
            refresh: { completions.append($0) }
        )
        testee.showNews { _ in }
        testee.showNews { _ in }

        // WHEN
        scrollView.contentOffset.y = 500
        completions[0]()
        // THEN
        XCTAssertEqual(completions.count, 1)

        // WHEN
        scrollView.contentOffset.y = 0
        testee.personDidArrive()
        // THEN
        XCTAssertEqual(completions.count, 2)
    }

    func test_showNews_whenALoadNeverEnds_shouldLoadAgainAfterSomeTime() {
        Clock.mockNow(Date())
        defer { Clock.reset() }
        let testee = makeRefresh(newsAfterRefresh: nil)
        testee.showNews { _ in }
        testee.showNews { _ in }
        XCTAssertEqual(refreshCount, 1)

        Clock.mockNow(Clock.now.addingTimeInterval(11))
        testee.showNews { _ in }
        XCTAssertEqual(refreshCount, 2)
    }

    // MARK: - News at the end of the page

    func test_showNews_whenTheNewsStandsAtTheEnd_shouldBeTrueOnlyThere() {
        // WHEN the person stands at the newest message, and the keyboard covers a part of the page
        scrollView.contentInset.bottom = 200
        scrollView.contentOffset.y = 1600
        // THEN
        XCTAssertEqual(showNews(newsAfterRefresh: testData.new, newsPlace: .end), true)
        XCTAssertEqual(refreshCount, 1)

        // WHEN the person reads further up
        news = testData.old
        scrollView.contentOffset.y = 0
        // THEN
        XCTAssertEqual(showNews(newsAfterRefresh: testData.new, newsPlace: .end), false)
        XCTAssertEqual(refreshCount, 1)
        XCTAssertEqual(scrollView.contentOffset.y, 0)

        // WHEN all messages have room
        scrollView.contentSize.height = 100
        // THEN
        XCTAssertEqual(showNews(newsAfterRefresh: testData.new, newsPlace: .end), true)
        XCTAssertEqual(refreshCount, 2)
    }

    func test_showNews_whenTheMessageIsLaterThanItsNotice_shouldShowTheNoticeAndLookOnceMore() {
        scrollView.contentOffset.y = 1400
        let testee = makeRefresh(newsAfterRefresh: testData.old, newsPlace: .end)
        var isShown: Bool?

        testee.showNews(settleTime: 0, secondLookTime: 0.5) { isShown = $0 }
        waitUntil(5) { isShown != nil }
        // THEN
        XCTAssertEqual(isShown, false)
        XCTAssertEqual(refreshCount, 1)

        waitUntil(5) { refreshCount == 2 }
        RunLoop.main.run(until: Date() + 1)
        XCTAssertEqual(refreshCount, 2)
    }

    func test_showNewsWhenTheAppComesBack_shouldAskOnlyWhereTheNewsStands() {
        let testee = makeRefresh(newsAfterRefresh: testData.new, newsPlace: .end)
        testee.showNewsWhenTheAppComesBack()

        // WHEN the person reads further up
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        RunLoop.main.run(until: Date() + 1.2)
        // THEN
        XCTAssertEqual(refreshCount, 0)

        // WHEN the person stands at the newest message
        scrollView.contentOffset.y = 1400
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        RunLoop.main.run(until: Date() + 1.2)
        // THEN
        XCTAssertEqual(refreshCount, 1)
    }

    // MARK: - Back at the news

    func test_personDidArrive_shouldLoadWhatCameInTheMeantime() {
        Clock.mockNow(Date())
        defer { Clock.reset() }
        let testee = makeRefresh(newsAfterRefresh: testData.new, newsPlace: .end)

        // WHEN nothing has come, and the page is new
        testee.personDidArrive()
        // THEN
        XCTAssertEqual(refreshCount, 0)

        // WHEN a notice came while the person read further up
        testee.showNews { XCTAssertEqual($0, false) }
        XCTAssertEqual(refreshCount, 0)
        testee.personDidArrive()
        // THEN it loads once
        XCTAssertEqual(refreshCount, 1)
        testee.personDidArrive()
        XCTAssertEqual(refreshCount, 1)

        // WHEN there was no notice for some time
        Clock.mockNow(Clock.now.addingTimeInterval(31))
        testee.personDidArrive()
        // THEN
        XCTAssertEqual(refreshCount, 2)
    }

    func test_personDidArrive_whenTheLoadHasFailed_shouldLoadAgainTheNextTime() {
        Clock.mockNow(Date())
        defer { Clock.reset() }
        var hasFailed = true
        let testee = makeRefresh(newsAfterRefresh: testData.old, newsPlace: .end) { hasFailed }
        testee.showNews { XCTAssertEqual($0, false) }

        // WHEN there is no network
        testee.personDidArrive()
        XCTAssertEqual(refreshCount, 1)
        // THEN the message is still missing
        testee.personDidArrive()
        XCTAssertEqual(refreshCount, 2)

        // WHEN the server answers
        hasFailed = false
        testee.personDidArrive()
        XCTAssertEqual(refreshCount, 3)
        // THEN
        testee.personDidArrive()
        XCTAssertEqual(refreshCount, 3)
    }

    func test_personIsPerhapsBack_shouldLoadOnlyWhereTheNewsStands() {
        let testee = makeRefresh(newsAfterRefresh: testData.new)
        let news = PassthroughSubject<Void, Never>()
        testee.follow(news.eraseToAnyPublisher())

        // WHEN somebody writes while the person reads older rows
        scrollView.contentOffset.y = 500
        news.send()
        testee.personIsPerhapsBack()
        // THEN
        XCTAssertEqual(refreshCount, 0)

        // WHEN
        scrollView.contentOffset.y = 0
        testee.personIsPerhapsBack()
        testee.personIsPerhapsBack()
        // THEN
        XCTAssertEqual(refreshCount, 1)

        // WHEN the person stands at the newest row
        news.send()
        // THEN
        XCTAssertEqual(refreshCount, 2)
    }

    // MARK: - Finger

    func test_waitForTheFinger_shouldAnswerWhenItIsGone() {
        let touched = TouchedScrollView(frame: scrollView.frame)
        touched.contentSize = scrollView.contentSize
        window.addSubview(touched)
        scrollView = touched
        let testee = makeRefresh(newsAfterRefresh: testData.new)
        var answer: Bool?

        // WHEN
        touched.isTouched = true
        testee.waitForTheFinger { answer = $0 }
        RunLoop.main.run(until: Date() + 0.3)
        // THEN
        XCTAssertEqual(answer, nil)

        // WHEN
        touched.isTouched = false
        waitUntil(5) { answer != nil }
        // THEN
        XCTAssertEqual(answer, true)

        // WHEN the person has scrolled down
        touched.contentOffset.y = 500
        testee.waitForTheFinger { answer = $0 }
        // THEN
        XCTAssertEqual(answer, false)
    }

    // MARK: - Page of a notice

    func test_noticeRefresh_shouldFindThePageInsideTheOneWithTheAddress() {
        let outer = UIViewController()
        let inner = UIViewController()
        outer.embed(inner, in: outer.view)
        outer.openedAddress = URL(string: "/conversations/12")
        inner.noticeRefresh = makeRefresh(newsAfterRefresh: nil)
        let navigation = UINavigationController(rootViewController: outer)
        window.rootViewController = navigation
        window.isHidden = false
        window.layoutIfNeeded()

        XCTAssertNotNil(navigation.noticeRefresh { $0.path == "/conversations/12" })
        XCTAssertNil(navigation.noticeRefresh { $0.path == "/conversations/13" })

        // WHEN another page lies over it
        navigation.setViewControllers([outer, UIViewController()], animated: false)
        window.layoutIfNeeded()
        // THEN
        XCTAssertNil(navigation.noticeRefresh { $0.path == "/conversations/12" })

        window.isHidden = true
    }

    // MARK: - Private helpers

    private func answer(of testee: NoticeRefresh) -> Bool? {
        var answer: Bool?
        testee.showNews(settleTime: 0.05) { answer = $0 }
        waitUntil(5) { answer != nil }
        // The page looks at its news after the answer too
        RunLoop.main.run(until: Date() + 0.1)
        return answer
    }

    private func makeRefresh(
        newsAfterRefresh: [String]?,
        newsPlace: NoticeRefresh.NewsPlace = .beginning,
        hasOneNoticeForEach: Bool = false,
        hasFailed: @escaping () -> Bool = { false }
    ) -> NoticeRefresh {
        NoticeRefresh(
            newsPlace: newsPlace,
            scrollView: { [weak self] in self?.scrollView },
            news: { [weak self] in self?.news ?? [] },
            hasOneNoticeForEach: hasOneNoticeForEach,
            refresh: { [weak self] completion in
                self?.refreshCount += 1
                guard let newsAfterRefresh else { return }
                self?.news = newsAfterRefresh
                completion()
            },
            hasFailed: hasFailed
        )
    }

    private func answersOfTwoNotices(afterFirst: [String], afterSecond: [String], secondFails: Bool = false) -> [Bool?] {
        var completions: [() -> Void] = []
        var hasFailed = false
        var answers: [Bool?] = [nil, nil]
        let testee = NoticeRefresh(
            scrollView: { [weak self] in self?.scrollView },
            news: { [weak self] in self?.news ?? [] },
            hasOneNoticeForEach: true,
            refresh: { completions.append($0) },
            hasFailed: { hasFailed }
        )
        testee.showNews(settleTime: 0.05) { answers[0] = $0 }
        testee.showNews(settleTime: 0.05) { answers[1] = $0 }

        news = afterFirst
        completions[0]()
        waitUntil(5) { answers[0] != nil }
        news = afterSecond
        hasFailed = secondFails
        completions[1]()
        waitUntil(5) { answers[1] != nil }
        return answers
    }

    private func showNews(newsAfterRefresh: [String]?, newsPlace: NoticeRefresh.NewsPlace = .beginning) -> Bool? {
        var result: Bool?
        let answered = expectation(description: "answered once")
        makeRefresh(newsAfterRefresh: newsAfterRefresh, newsPlace: newsPlace).showNews(timeout: 0.2, settleTime: 0.05) {
            result = $0
            answered.fulfill()
        }
        wait(for: [answered], timeout: 2)
        return result
    }
}

private final class TouchedScrollView: UIScrollView {
    var isTouched = false
    override var isTracking: Bool { isTouched }
}
