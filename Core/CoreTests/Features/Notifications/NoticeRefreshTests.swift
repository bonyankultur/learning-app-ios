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

    private func makeRefresh(newsAfterRefresh: [String]?) -> NoticeRefresh {
        NoticeRefresh(
            scrollView: { [weak self] in self?.scrollView },
            news: { [weak self] in self?.news ?? [] },
            refresh: { [weak self] completion in
                self?.refreshCount += 1
                guard let newsAfterRefresh else { return }
                self?.news = newsAfterRefresh
                completion()
            }
        )
    }

    private func showNews(newsAfterRefresh: [String]?) -> Bool? {
        var result: Bool?
        let answered = expectation(description: "answered once")
        makeRefresh(newsAfterRefresh: newsAfterRefresh).showNews(timeout: 0.2, settleTime: 0.05) {
            result = $0
            answered.fulfill()
        }
        wait(for: [answered], timeout: 2)
        return result
    }
}
