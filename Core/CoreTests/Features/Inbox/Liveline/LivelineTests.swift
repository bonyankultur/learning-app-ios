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
import CombineSchedulers
@testable import Core
import TestsFoundation
import XCTest

final class LivelineTests: CoreTestCase {

    private static let ready = #"{"v":1,"type":"ready"}"#
    private static let unread = #"{"v":1,"type":"unread"}"#

    private var transport: LivelineTransportMock!
    private var scheduler: TestSchedulerOf<DispatchQueue>!
    private var testee: Liveline!
    private var news: [Liveline.News]!
    /// Not taken away at the end of a test: `UnreadMessageCount.shared` lives on, and its question can come during the next class.
    private var countRequests = 0
    private var subscription: AnyCancellable?

    override func setUp() {
        super.setUp()
        transport = .init()
        scheduler = DispatchQueue.test
        testee = Liveline(transport: transport, scheduler: scheduler.eraseToAnyScheduler()) { LivelineRules { 0 } }
        news = []
        countRequests = 0
        // As in the app, where nobody has a line before they have opened an account
        environment.userDidLogin(session: currentSession)
        subscription = testee.didHear.sink { [weak self] in self?.news.append($0) }
        mockCanvas()
        testee.start()
    }

    override func tearDown() {
        subscription = nil
        goToBackground()
        testee = nil
        transport = nil
        scheduler = nil
        news = nil
        TabBarBadgeCounts.unreadMessageCount = 0
        super.tearDown()
    }

    // MARK: - Status

    func test_status_whenTheLineIsNotThere_shouldNotConnect() {
        transport.status = .off
        comeToFront()

        scheduler.advance(by: .seconds(3600))

        XCTAssertEqual(transport.askCount, 1)
        XCTAssertEqual(transport.lines.count, 0)
        XCTAssertEqual(testee.isReady, false)

        // WHEN it is switched on, and the app comes to the front again
        transport.status = .on
        goToBackground()
        comeToFront()
        // THEN
        XCTAssertEqual(transport.lines.count, 1)
    }

    func test_status_whenThereIsNoNetwork_shouldAskAgain() {
        transport.status = .unknown
        comeToFront()
        transport.status = .on

        scheduler.advance(by: .seconds(1))

        XCTAssertEqual(transport.askCount, 2)
        XCTAssertEqual(transport.lines.count, 1)
    }

    // MARK: - Ready

    func test_line_whenItIsReady_shouldLoadOnce() {
        comeToFront()
        XCTAssertEqual(transport.lines.last?.server, currentSession.baseURL)
        XCTAssertEqual(transport.lines.last?.key, currentSession.accessToken)

        // WHEN it says something before that
        hear(conversation: "42")
        // THEN
        XCTAssertEqual(news, [])

        // WHEN
        transport.lines.last?.didHear(Self.ready)
        transport.lines.last?.didHear(Self.ready)
        hear(conversation: "42")
        // THEN
        XCTAssertEqual(testee.isReady, true)
        XCTAssertEqual(news, [.everything, .conversation(id: "42")])
    }

    func test_line_whenItIsNeverReady_shouldTryAgain() {
        comeToFront()

        scheduler.advance(by: .seconds(21))

        XCTAssertEqual(transport.lines.count, 2)
        XCTAssertEqual(transport.lines.first?.isClosed, true)
    }

    func test_unread_whenManyComeTogether_shouldAskOnce() {
        makeReadyLine()
        scheduler.advance(by: .seconds(1))
        waitUntil(5, shouldFail: true) { countRequests == 1 }

        (1...20).forEach { _ in transport.lines.last?.didHear(Self.unread) }
        scheduler.advance(by: .seconds(1))

        waitUntil(5, shouldFail: true) { countRequests == 2 }
        drainMainQueue()
        XCTAssertEqual(countRequests, 2)
    }

    // MARK: - End

    func test_end_whenTheNetworkBreaks_shouldConnectAgainAndLoadOnce() {
        makeReadyLine()

        transport.lines.last?.didEnd(.network)
        // THEN
        XCTAssertEqual(testee.isReady, false)
        scheduler.advance(by: .seconds(0.9))
        XCTAssertEqual(transport.lines.count, 1)
        scheduler.advance(by: .seconds(0.1))
        XCTAssertEqual(transport.lines.count, 2)

        transport.lines.last?.didHear(Self.ready)
        XCTAssertEqual(news, [.everything, .everything])
        // It has asked for the status only once
        XCTAssertEqual(transport.askCount, 1)
    }

    func test_end_whenTheOldLineSpeaksOnceMore_shouldNotListen() {
        makeReadyLine()
        let old = transport.lines.last
        old?.didEnd(.code(1001))
        scheduler.advance(by: .seconds(1))

        old?.didHear(Self.ready)
        old?.didEnd(.network)

        XCTAssertEqual(testee.isReady, false)
        XCTAssertEqual(transport.lines.count, 2)
        XCTAssertEqual(transport.lines.last?.isClosed, false)
    }

    func test_end_whenItIsSwitchedOff_shouldStayAwayUntilTheAppComesBack() {
        makeReadyLine()

        transport.lines.last?.didEnd(.code(4410))
        scheduler.advance(by: .seconds(3600))
        XCTAssertEqual(transport.lines.count, 1)

        // WHEN the app was never away
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        // THEN
        XCTAssertEqual(transport.lines.count, 1)

        goToBackground()
        comeToFront()
        XCTAssertEqual(transport.lines.count, 2)
    }

    func test_end_whenThereAreTooManyLines_shouldWaitAMinute() {
        comeToFront()

        transport.lines.last?.didEnd(.code(4429))

        scheduler.advance(by: .seconds(59))
        XCTAssertEqual(transport.lines.count, 1)
        scheduler.advance(by: .seconds(1))
        XCTAssertEqual(transport.lines.count, 2)
    }

    // MARK: - Key

    func test_keyRefused_shouldAskCanvasAndConnectWithTheNewestKey() {
        makeReadyLine()
        scheduler.advance(by: .seconds(1))
        waitUntil(5, shouldFail: true) { countRequests == 1 }
        let renewed = currentSession.refresh(accessToken: "some new key", expiresAt: nil)
        api.mock(GetConversationsUnreadCountRequest()) { [weak self] _ in
            self?.environment.currentSession = renewed
            return (.init(unread_count: 7), HTTPURLResponse(url: .make(), statusCode: 200, httpVersion: nil, headerFields: nil), nil)
        }

        transport.lines.last?.didEnd(.code(4401))
        waitUntil(5, shouldFail: true) { transport.lines.count == 2 }
        XCTAssertEqual(transport.lines.last?.key, "some new key")

        // WHEN this one is refused too
        transport.lines.last?.didEnd(.code(4401))
        drainMainQueue()
        scheduler.advance(by: .seconds(3600))
        // THEN
        XCTAssertEqual(transport.lines.count, 2)
    }

    func test_keyRefused_whenItHappensAfterEachReady_shouldNotGoOnWithoutAnEnd() {
        api.mock(GetConversationsUnreadCountRequest()) { _ in
            (.init(unread_count: 7), HTTPURLResponse(url: .make(), statusCode: 200, httpVersion: nil, headerFields: nil), nil)
        }
        makeReadyLine()

        // WHEN the line does not last
        transport.lines.last?.didEnd(.code(4401))
        waitUntil(5, shouldFail: true) { transport.lines.count == 2 }
        transport.lines.last?.didHear(Self.ready)
        transport.lines.last?.didEnd(.code(4401))
        drainMainQueue()
        scheduler.advance(by: .seconds(3600))
        // THEN
        XCTAssertEqual(transport.lines.count, 2)

        // WHEN it lasts, the key can end each hour
        goToBackground()
        makeReadyLine()
        XCTAssertEqual(transport.lines.count, 3)
        for count in 4...6 {
            scheduler.advance(by: .seconds(31))
            transport.lines.last?.didEnd(.code(4401))
            waitUntil(5, shouldFail: true) { transport.lines.count == count }
            transport.lines.last?.didHear(Self.ready)
        }
        // THEN
        XCTAssertEqual(testee.isReady, true)
    }

    func test_keyRefused_whenCanvasDoesNotAnswer_shouldTryAgain() {
        makeReadyLine()
        api.mock(GetConversationsUnreadCountRequest(), error: URLError(.notConnectedToInternet))

        transport.lines.last?.didEnd(.code(4401))
        drainMainQueue()
        scheduler.advance(by: .seconds(1))

        XCTAssertEqual(transport.lines.count, 2)
    }

    // MARK: - Ping

    func test_ping_whenNobodyAnswers_shouldTakeANewLine() {
        makeReadyLine()

        // WHEN the server answers
        scheduler.advance(by: .seconds(25))
        XCTAssertEqual(transport.lines.last?.pingCount, 1)
        transport.lines.last?.answerPing()
        scheduler.advance(by: .seconds(25))
        // THEN
        XCTAssertEqual(transport.lines.last?.pingCount, 2)
        XCTAssertEqual(testee.isReady, true)

        // WHEN it does not
        scheduler.advance(by: .seconds(25))
        // THEN
        XCTAssertEqual(testee.isReady, false)
        XCTAssertEqual(transport.lines.first?.isClosed, true)
        scheduler.advance(by: .seconds(1))
        XCTAssertEqual(transport.lines.count, 2)
    }

    // MARK: - App

    func test_background_shouldCloseTheLine() {
        makeReadyLine()

        goToBackground()
        scheduler.advance(by: .seconds(3600))

        XCTAssertEqual(transport.lines.count, 1)
        XCTAssertEqual(transport.lines.last?.isClosed, true)
        XCTAssertEqual(testee.isReady, false)
    }

    // MARK: - Person

    func test_person_whenAnotherOneOpensTheApp_shouldHearNothingOfTheFirst() {
        makeReadyLine()
        let first = transport.lines.last

        // WHEN
        environment.userDidLogin(session: .make(accessToken: "some other key", userID: "42"))
        // THEN
        XCTAssertEqual(first?.isClosed, true)
        XCTAssertEqual(transport.lines.count, 2)
        XCTAssertEqual(transport.lines.last?.key, "some other key")
        news = []
        first?.didHear(Self.ready)
        first?.didHear(#"{"v":1,"type":"conversation","id":"42"}"#)
        XCTAssertEqual(news, [])
    }

    func test_person_whenTheyLogOut_shouldEndTheLineAtOnce() {
        // The logout deletes the files of its person, and the other tests need those of theirs
        let person = LoginSession.make(accessToken: "some key", userID: "7")
        environment.userDidLogin(session: person)
        makeReadyLine()
        news = []

        environment.userDidLogout(session: person)
        // THEN
        XCTAssertEqual(transport.lines.last?.key, "some key")
        XCTAssertEqual(transport.lines.last?.isClosed, true)
        XCTAssertEqual(testee.isReady, false)
        hear(conversation: "42")
        scheduler.advance(by: .seconds(3600))
        XCTAssertEqual(news, [])
        XCTAssertEqual(transport.lines.count, 1)
    }

    func test_person_whenTheStartPageOpens_shouldEndTheLineAtOnce() {
        makeReadyLine()

        environment.widgetUserDidLogout()
        // THEN
        XCTAssertEqual(transport.lines.last?.isClosed, true)

        // WHEN another account works in the background, and nobody has opened one
        environment.userDidLogin(session: .make(userID: "42"), isSilent: true)
        scheduler.advance(by: .seconds(3600))
        // THEN
        XCTAssertEqual(transport.lines.count, 1)
        XCTAssertEqual(transport.askCount, 1)
    }

    func test_person_whenTheyActAsSomebodyElse_shouldHaveNoLine() {
        let child = currentSession.childView(of: .make(id: "42"))
        let testStudent = LoginSession.make(masquerader: URL(string: "https://canvas.instructure.com/fake-students/1"))

        for session in [child, testStudent] {
            environment.userDidLogin(session: session)
            comeToFront()
            scheduler.advance(by: .seconds(3600))
            goToBackground()
        }

        XCTAssertEqual(transport.askCount, 0)
        XCTAssertEqual(transport.lines.count, 0)
    }

    func test_person_whenTheServerIsNotSecure_shouldHaveNoLine() throws {
        environment.userDidLogin(session: .make(baseURL: try XCTUnwrap(URL(string: "http://canvas.instructure.com"))))

        comeToFront()

        XCTAssertEqual(transport.askCount, 0)
    }

    func test_person_whenAnotherAccountWorksInTheBackground_shouldNotListen() {
        makeReadyLine()
        news = []

        environment.userDidLogin(session: .make(userID: "42"), isSilent: true)
        hear(conversation: "42")
        hear(conversation: "7")
        scheduler.advance(by: .seconds(1))
        // THEN
        XCTAssertEqual(news, [])
        XCTAssertEqual(transport.lines.count, 1)

        // WHEN the account of the person is back
        environment.userDidLogin(session: currentSession)
        scheduler.advance()
        // THEN everything loads once
        XCTAssertEqual(news, [.everything])
        XCTAssertEqual(transport.lines.count, 1)

        // WHEN nothing came in the meantime
        environment.userDidLogin(session: .make(userID: "42"), isSilent: true)
        environment.userDidLogin(session: currentSession)
        scheduler.advance()
        // THEN
        XCTAssertEqual(news, [.everything])
    }

    func test_person_whenTheLineGetsReadyDuringTheWorkOfAnotherAccount_shouldLoadLater() {
        comeToFront()
        environment.userDidLogin(session: .make(userID: "42"), isSilent: true)

        transport.lines.last?.didHear(Self.ready)
        scheduler.advance()
        XCTAssertEqual(testee.isReady, true)
        XCTAssertEqual(news, [])

        environment.userDidLogin(session: currentSession)
        scheduler.advance()
        XCTAssertEqual(news, [.everything])
    }

    // MARK: - Pages

    func test_news_shouldReachOnlyThePageOfTheConversation() {
        var openTalk = 0
        var otherTalk = 0
        var list = 0
        var subscriptions = Set<AnyCancellable>()
        testee.news(of: "42").sink { openTalk += 1 }.store(in: &subscriptions)
        testee.news(of: "7").sink { otherTalk += 1 }.store(in: &subscriptions)
        let messageNews = MessageNews()
        messageNews.news(line: testee).sink { list += 1 }.store(in: &subscriptions)

        // WHEN a notice comes without a line
        messageNews.didGetNotice.send()
        XCTAssertEqual([openTalk, otherTalk, list], [0, 0, 1])

        // WHEN the line is ready
        makeReadyLine()
        XCTAssertEqual([openTalk, otherTalk, list], [1, 1, 2])

        // WHEN somebody writes, and the notice for it comes later
        hear(conversation: "42")
        messageNews.didGetNotice.send()
        XCTAssertEqual([openTalk, otherTalk, list], [2, 1, 3])
    }

    // MARK: - Request

    func test_request_shouldHaveTheKeyOnlyInTheHeader() throws {
        let server = try XCTUnwrap(URL(string: "https://school.example.com:8462"))

        let request = LivelineWebTransport.request(to: server, key: "some key")

        XCTAssertEqual(request.url?.absoluteString, "wss://school.example.com:8462/liveline/v1")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer some key")
    }

    // MARK: - Private helpers

    private func mockCanvas() {
        api.mock(GetConversationsUnreadCountRequest()) { [weak self] _ in
            self?.countRequests += 1
            return (.init(unread_count: 7), nil, nil)
        }
    }

    private func makeReadyLine() {
        comeToFront()
        transport.lines.last?.didHear(Self.ready)
    }

    private func hear(conversation id: String) {
        transport.lines.last?.didHear(#"{"v":1,"type":"conversation","id":"\#(id)"}"#)
    }

    private func comeToFront() {
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    private func goToBackground() {
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
    }
}

private final class LivelineTransportMock: LivelineTransport {
    var status = LivelineRules.Status.on
    private(set) var askCount = 0
    private(set) var lines: [LivelineConnectionMock] = []

    func askStatus(of server: URL, completion: @escaping (LivelineRules.Status) -> Void) {
        askCount += 1
        completion(status)
    }

    func connect(
        to server: URL,
        key: String,
        didHear: @escaping (String) -> Void,
        didEnd: @escaping (LivelineRules.End) -> Void
    ) -> LivelineConnection {
        let line = LivelineConnectionMock(server: server, key: key, didHear: didHear, didEnd: didEnd)
        lines.append(line)
        return line
    }
}

private final class LivelineConnectionMock: LivelineConnection {
    let server: URL
    let key: String
    let didHear: (String) -> Void
    let didEnd: (LivelineRules.End) -> Void
    private(set) var pingCount = 0
    private(set) var isClosed = false
    private var didAnswerPing: (() -> Void)?

    init(server: URL, key: String, didHear: @escaping (String) -> Void, didEnd: @escaping (LivelineRules.End) -> Void) {
        self.server = server
        self.key = key
        self.didHear = didHear
        self.didEnd = didEnd
    }

    func ping(didAnswer: @escaping () -> Void) {
        pingCount += 1
        didAnswerPing = didAnswer
    }

    func answerPing() {
        didAnswerPing?()
    }

    func close() {
        isClosed = true
    }
}
