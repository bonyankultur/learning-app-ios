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

final class MessageDraftWatcherTests: CoreTestCase {

    private var testee: MessageDraftWatcher!
    private var store: MessageDraftStore!
    private var outcomes: [SendAttempt.Outcome] = []
    private var askedOwners: [String] = []
    private var askedTexts: [[String]] = []
    private var scheduler: TestSchedulerOf<DispatchQueue>!
    private var processManager: MockProcessManager!
    private var conversationCount = 100
    private var root: URL { workingDirectory.appendingPathComponent("MessageDraftWatcherTests", isDirectory: true) }

    override func setUp() {
        super.setUp()
        outcomes = [.notSent]
        askedOwners = []
        askedTexts = []
        store = .init(place: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
        scheduler = DispatchQueue.test
        processManager = .init()
        testee = .init(store: store, scheduler: scheduler.eraseToAnyScheduler(), processManager: processManager) { [weak self] _, owner, attempts in
            self?.askedOwners.append(owner.userID)
            self?.askedTexts.append(attempts.map(\.parameters.body))
            return Just(self?.outcomes ?? []).setFailureType(to: Error.self).eraseToAnyPublisher()
        }
    }

    override func tearDown() {
        testee = nil
        store = nil
        scheduler = nil
        processManager = nil
        Clock.reset()
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    func test_start_whenTheMessageHasArrived_shouldTakeTheDraftAway() throws {
        try store.save(makeDraft(id: "1", secondsAgo: 90), of: currentSession)
        // Also one that was no longer expected
        try store.save(makeDraft(id: "2", secondsAgo: 9000), of: currentSession)
        outcomes = [.sent]

        testee.start(env: environment)

        waitUntil(5) { store.drafts(of: currentSession).isEmpty }
    }

    func test_look_whenTheMessageIsNotThere_shouldKeepTheDraft() throws {
        try store.save(makeDraft(id: "1", secondsAgo: 90), of: currentSession)

        testee.start(env: environment)
        waitUntil(5) { askedOwners.count == 1 }
        drainMainQueue()

        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.waiting])
    }

    func test_look_shouldAskOnlyForMessagesThatWereSentAsTheyAre() throws {
        // Never sent, and changed since
        try store.save(.make(id: "1", session: currentSession), of: currentSession)
        var changed = makeDraft(id: "2", secondsAgo: 90)
        changed.content.text = "other text"
        try store.save(changed, of: currentSession)

        testee.start(env: environment)

        XCTAssertEqual(askedOwners, [])
    }

    func test_look_shouldAskOnlyWithTheLoginOfTheOwner() throws {
        environment.userDidLogin(session: currentSession)
        try store.save(makeDraft(id: "1", secondsAgo: 90), of: currentSession)

        // WHEN another account works in the background, or another person has opened the app
        let other = LoginSession.make(userID: "some other id")
        environment.userDidLogin(session: other, isSilent: true)
        testee.start(env: environment)
        environment.userDidLogin(session: other)
        testee.look()
        // THEN
        XCTAssertEqual(askedOwners, [])

        // WHEN
        environment.userDidLogin(session: currentSession)
        testee.look()
        // THEN
        XCTAssertEqual(askedOwners, [currentSession.userID])
    }

    func test_look_whenThePersonHasOpenedItInTheMeantime_shouldNotTakeItAway() throws {
        try store.save(makeDraft(id: "1", secondsAgo: 90), of: currentSession)
        let answer = PassthroughSubject<[SendAttempt.Outcome], Error>()
        testee = .init(store: store) { _, _, _ in answer.eraseToAnyPublisher() }
        testee.start(env: environment)

        store.setOpen(true, "1")
        answer.send([.sent])
        drainMainQueue()
        store.setOpen(false, "1")

        XCTAssertEqual(store.drafts(of: currentSession).count, 1)
    }

    func test_state_whenTheWaitingIsOver_shouldSayNotSentOnlyIfTheServerKnowsIt() throws {
        // WHEN nobody has asked
        try store.save(makeDraft(id: "1", secondsAgo: 601), of: currentSession)
        // THEN
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.maybeSent])

        // WHEN the answer is not clear
        outcomes = [.unclear]
        testee.start(env: environment)
        waitUntil(5) { askedOwners.count == 1 }
        drainMainQueue()
        // THEN
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.maybeSent])

        // WHEN some receivers have it
        outcomes = [.missing(recipientIDs: ["2"])]
        testee.look()
        waitUntil(5) { askedOwners.count == 2 }
        drainMainQueue()
        // THEN
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.maybeSent])

        // WHEN the server does not have it
        outcomes = [.notSent]
        testee.look()
        // THEN
        waitUntil(5) { store.drafts(of: currentSession).map(\.state) == [.notSent] }

        // WHEN it is there all the same
        outcomes = [.sent]
        drainMainQueue()
        testee.look()
        // THEN
        waitUntil(5) { store.drafts(of: currentSession).isEmpty }
    }

    func test_state_whileTheMessageCanStillArrive_shouldNotRememberThatItIsMissing() throws {
        try store.save(makeDraft(id: "1", secondsAgo: 90), of: currentSession)

        testee.start(env: environment)
        waitUntil(5) { askedOwners.count == 1 }
        drainMainQueue()

        XCTAssertNil(store.drafts(of: currentSession).first?.isKnownMissing)
    }

    func test_look_whenThePersonHasSentTwoTexts_shouldAskOnlyForTheLastOne() throws {
        var draft = makeDraft(id: "1", secondsAgo: 90)
        let olderAttempt = SendAttempt(
            parameters: .init(subject: "", body: "older text", recipientIDs: ["1"], bulkMessage: false),
            isAnswer: false,
            startedAt: Date().addingTimeInterval(-200)
        )
        draft.attempts.insert(olderAttempt, at: 0)
        try store.save(draft, of: currentSession)

        testee.start(env: environment)

        XCTAssertEqual(askedTexts, [[draft.content.text]])
    }

    func test_look_whenThePersonHasChangedItInTheMeantime_shouldNotTakeItAway() throws {
        var draft = makeDraft(id: "1", secondsAgo: 9000)
        try store.save(draft, of: currentSession)
        let answer = PassthroughSubject<[SendAttempt.Outcome], Error>()
        testee = .init(store: store) { _, _, _ in answer.eraseToAnyPublisher() }
        testee.start(env: environment)

        draft.content.text = "other text"
        try store.save(draft, of: currentSession)
        answer.send([.sent])
        drainMainQueue()

        XCTAssertEqual(store.drafts(of: currentSession).map(\.content.text), ["other text"])
    }

    func test_watcher_shouldLookAgainAtTheNextMoment() throws {
        // A slow computer needs some of the time before that moment for the start
        try store.save(makeDraft(id: "1", secondsAgo: 57), of: currentSession)

        testee.start(env: environment)
        XCTAssertEqual(askedOwners.count, 1)

        waitUntil(15) { askedOwners.count == 2 }
        XCTAssertEqual(askedOwners.count, 2)
    }

    func test_watcher_whenADraftChangesShortlyBeforeTheTimer_shouldNotMissTheMoment() throws {
        let draft = makeDraft(id: "1", secondsAgo: 57)
        let moment = try XCTUnwrap(draft.lastSentAt).addingTimeInterval(60)
        try store.save(draft, of: currentSession)
        testee.start(env: environment)
        XCTAssertEqual(askedOwners.count, 1)

        // WHEN the timer has a tenth of a second left
        RunLoop.main.run(until: moment.addingTimeInterval(0.04))
        NotificationCenter.default.post(name: MessageDraftStore.didChange, object: nil)

        // THEN
        waitUntil(5) { askedOwners.count == 2 }
        XCTAssertEqual(askedOwners.count, 2)
    }

    // MARK: - Page that has closed

    func test_follow_whenTheServerHasFailed_shouldAskOnceAndSayTheTruth() throws {
        // WHEN the message is not there
        try followAnswer(500, outcomes: [.notSent])
        // THEN
        waitUntil(5) { store.drafts(of: currentSession).map(\.state) == [.notSent] }
        XCTAssertEqual(store.drafts(of: currentSession).first?.attempts, [])

        // WHEN it is
        try followAnswer(500, outcomes: [.sent])
        // THEN
        waitUntil(5) { store.drafts(of: currentSession).isEmpty }
    }

    func test_follow_whenNothingIsClear_shouldWait() throws {
        for (status, outcomes) in [(500, [SendAttempt.Outcome.unclear]), (500, []), (503, [.notSent])] {
            try followAnswer(status, outcomes: outcomes)
            drainMainQueue()

            XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.waiting])
        }
    }

    /// The open line says "something new" for the own message too, often before the send has its result.
    func test_look_whileTheResultOfTheSendIsExpected_shouldNotAskTheServer() throws {
        testee.start(env: environment)
        let draft = makeAnswer(id: "1", secondsAgo: 0)
        try store.save(draft, of: currentSession)
        var promise: ((Result<URLResponse?, Error>) -> Void)?
        _ = testee.sendInTurn(draft, in: "42", owner: currentSession) { Future { promise = $0 } }

        testee.look()
        XCTAssertEqual(askedTexts.count, 0)

        // WHEN the send ends without a clear answer
        promise?(.failure(URLError(.timedOut)))
        testee.look()
        // THEN
        XCTAssertEqual(askedTexts.count, 1)
    }

    // MARK: - One after the other

    func test_sendInTurn_shouldWaitForTheResultOfTheOneBefore() throws {
        for error in [nil, URLError(.timedOut)] as [Error?] {
            let sends = try sendTwo()
            XCTAssertEqual(sends.started, ["1"])

            // WHEN the first one has arrived, or has failed
            sends.promises["1"]?(error.map { .failure($0) } ?? .success(nil))
            scheduler.advance()
            // THEN
            XCTAssertEqual(sends.started, ["1", "2"])

            // WHEN the time of the wait comes to its end
            scheduler.advance(by: 10)
            // THEN nothing goes out two times
            XCTAssertEqual(sends.started, ["1", "2"])
        }
    }

    func test_sendInTurn_whenTheOneBeforeHasNoResult_shouldGoAfterTenSeconds() throws {
        let sends = try sendTwo()

        scheduler.advance(by: 9)
        XCTAssertEqual(sends.started, ["1"])
        scheduler.advance(by: 1)
        XCTAssertEqual(sends.started, ["1", "2"])

        // WHEN there is no network at the start
        sends.promises["2"]?(.failure(URLError(.notConnectedToInternet)))
        // THEN it has never left the phone
        XCTAssertEqual((sends.errors["2"] as? URLError)?.code, .cannotConnectToHost)
        // The first one goes on
        sends.promises["1"]?(.success(nil))
        XCTAssertNil(sends.errors["1"])
    }

    func test_sendInTurn_whenThePersonLeavesTheApp_shouldSendAtOnce() throws {
        let sends = try sendTwo()
        // Each of them asks for time before the person leaves
        XCTAssertEqual(processManager.backgroundActivityRequestCount, 2)

        // WHEN
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        // THEN
        XCTAssertEqual(sends.started, ["1", "2"])

        // WHEN
        sends.promises["1"]?(.success(nil))
        scheduler.advance(by: 10)
        // THEN
        XCTAssertEqual(sends.started, ["1", "2"])
    }

    func test_sendInTurn_whenNoAnswerIsBeforeIt_shouldHaveBackgroundTimeUntilTheResult() throws {
        let draft = makeAnswer(id: "1", secondsAgo: 0)
        try store.save(draft, of: currentSession)
        var promise: ((Result<URLResponse?, Error>) -> Void)?
        _ = testee.sendInTurn(draft, in: "42", owner: currentSession) { Future { promise = $0 } }
        XCTAssertEqual(processManager.backgroundActivityRequestCount, 1)
        let hasReturned = expectation(description: "The thread is free")
        processManager.startActivity { hasReturned.fulfill() }

        promise?(.success(nil))

        wait(for: [hasReturned], timeout: 5)
    }

    func test_sendInTurn_whenTheBackgroundTimeComesAfterTheResult_shouldGiveItBackAtOnce() throws {
        let sends = try sendTwo()
        sends.promises["1"]?(.success(nil))
        scheduler.advance()
        sends.promises["2"]?(.success(nil))

        // WHEN the system gives the time only now
        let hasReturned = expectation(description: "The thread is free")
        processManager.startActivity { hasReturned.fulfill() }
        // THEN
        wait(for: [hasReturned], timeout: 5)
    }

    func test_sendInTurn_whenTheBackgroundTimeIsOver_shouldGiveTheThreadBack() throws {
        _ = try sendTwo()
        let hasReturned = expectation(description: "The thread is free")
        processManager.startActivity { hasReturned.fulfill() }

        // WHEN there is still no result
        processManager.expireActivity()
        // THEN
        wait(for: [hasReturned], timeout: 5)
    }

    func test_follow_whenAPageHasTheDraftOpen_shouldStillSayNotSent() throws {
        let draft = makeAnswer(id: "1", secondsAgo: 2)
        try store.save(draft, of: currentSession)
        store.setOpen(true, "1")

        testee.follow(Future { $0(.failure(URLError(.cannotConnectToHost))) }, of: draft, earlier: ([], nil, nil, nil), owner: currentSession)

        waitUntil(5) { store.allDrafts(of: currentSession).map(\.state) == [.notSent] }
        store.setOpen(false, "1")
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.notSent])
    }

    func test_sendInTurn_whenItsTimeHasPassed_shouldNotSend() throws {
        // WHEN the person has opened the message in the meantime
        var sends = try sendTwo()
        store.setOpen(true, "2")
        scheduler.advance(by: 10)
        // THEN
        XCTAssertEqual(sends.started, ["1"])
        XCTAssertEqual((sends.errors["2"] as? URLError)?.code, .cannotConnectToHost)
        store.setOpen(false, "2")

        // WHEN the app has slept
        sends = try sendTwo()
        Clock.mockNow(Date().addingTimeInterval(3600))
        scheduler.advance(by: 10)
        // THEN
        XCTAssertEqual(sends.started, ["1"])
        XCTAssertEqual((sends.errors["2"] as? URLError)?.code, .cannotConnectToHost)
    }

    // MARK: - Two equal answers

    func test_didArrive_shouldTellAllOthersOfTheConversation() throws {
        let first = makeAnswer(id: "1", secondsAgo: 20)
        let second = makeAnswer(id: "2", secondsAgo: 10)
        try store.save(first, of: currentSession)
        try store.save(second, of: currentSession)
        try store.save(makeAnswer(id: "3", conversationID: "43", secondsAgo: 5), of: currentSession)

        testee.didArrive(["8"], of: first.attempts[0], owner: currentSession)

        let others: [String: Set<String>] = store.drafts(of: currentSession).reduce(into: [:]) { $0[$1.id] = $1.attempts.first?.otherMessageIDs }
        XCTAssertEqual(others, ["2": ["8"]])
        // Also an attempt that is not on the phone yet
        let next = makeAnswer(id: "4", secondsAgo: 0).attempts[0]
        XCTAssertEqual(testee.knowingOthers(next, owner: currentSession).otherMessageIDs, ["8"])
        XCTAssertEqual(testee.knowingOthers(first.attempts[0], owner: currentSession).otherMessageIDs, nil)
        XCTAssertEqual(testee.knowingOthers(next, owner: .make(userID: "some other id")).otherMessageIDs, nil)
    }

    func test_didArrive_whenTheServerGivesNoID_shouldCountTheAnswerForAllEqualOnes() throws {
        let first = makeAnswer(id: "1", secondsAgo: 20)
        let second = makeAnswer(id: "2", secondsAgo: 10)
        try store.save(second, of: currentSession)

        testee.didArrive([SendAttempt.placeholderID], of: first.attempts[0], owner: currentSession)

        // Also after a new start of the app
        let nextTestee = MessageDraftWatcher(store: store) { _, _, _ in Empty().eraseToAnyPublisher() }
        let attempts = try XCTUnwrap(store.drafts(of: currentSession).first?.attempts)
        let question = nextTestee.question(about: attempts, of: "2", owner: currentSession)
        XCTAssertEqual(question.map(\.twinsBefore), [1])
        // Also an attempt that is not on the phone yet, but none with another text
        let next = makeAnswer(id: "3", secondsAgo: 0).attempts[0]
        XCTAssertEqual(testee.knowingOthers(next, owner: currentSession).takenEqualOnes, [first.attempts[0].startedAt: 1])
        let other = SendAttempt(
            parameters: .init(subject: "", body: "other text", recipientIDs: ["1"], conversationID: "42", bulkMessage: false),
            isAnswer: true,
            startedAt: Date()
        )
        XCTAssertEqual(testee.knowingOthers(other, owner: currentSession).takenEqualOnes, nil)
    }

    func test_forgetTaken_whenTheMessageIsThereAtThePress_shouldNotCountItForTheNextAnswer() throws {
        let first = makeAnswer(id: "1", secondsAgo: 120)
        let next = makeAnswer(id: "2", secondsAgo: 0).attempts[0]
        let taken = { self.testee.knowingOthers(next, owner: self.currentSession).takenEqualOnes }
        let forget = { (id: String, body: String, secondsAgo: TimeInterval) in
            let message = ConversationMessage.make(from: .make(id: id, created_at: Date().addingTimeInterval(-secondsAgo), body: body))
            self.testee.forgetTaken(in: "42", whoseMessagesAre: [message], owner: self.currentSession)
        }
        testee.didArrive([SendAttempt.placeholderID], of: first.attempts[0], owner: currentSession)
        XCTAssertEqual(taken(), [first.attempts[0].startedAt: 1])

        // WHEN there are only the placeholder, another text, and a message from long before
        forget(SendAttempt.placeholderID, "some text", 119)
        forget("6", "other text", 119)
        forget("7", "some text", 900)
        // THEN
        XCTAssertEqual(taken(), [first.attempts[0].startedAt: 1])

        // WHEN
        forget("8", "some text", 119)
        // THEN
        XCTAssertEqual(taken(), nil)
    }

    func test_question_shouldCountTheEqualAnswersThatWait() throws {
        try store.save(makeAnswer(id: "1", secondsAgo: 20), of: currentSession)
        try store.save(makeAnswer(id: "3", secondsAgo: 5), of: currentSession)
        // The server did not have this one at the last question, and it can still come
        var missing = makeAnswer(id: "4", secondsAgo: 15)
        missing.isKnownMissing = true
        try store.save(missing, of: currentSession)
        let draft = makeAnswer(id: "2", secondsAgo: 10)
        try store.save(draft, of: currentSession)

        let question = testee.question(about: draft.attempts, of: "2", owner: currentSession)

        XCTAssertEqual(question.map(\.twinsBefore), [2])
        XCTAssertEqual(question.map(\.twinsAfter), [1])
    }

    func test_question_whenAnEqualAnswerIsOpenOnAPage_shouldCountItToo() throws {
        try store.save(makeAnswer(id: "1", secondsAgo: 20), of: currentSession)
        let draft = makeAnswer(id: "2", secondsAgo: 10)
        try store.save(draft, of: currentSession)
        store.setOpen(true, "1")
        defer { store.setOpen(false, "1") }

        XCTAssertEqual(testee.question(about: draft.attempts, of: "2", owner: currentSession).map(\.twinsBefore), [1])
    }

    func test_didArrive_whenADraftIsOpenOnAPage_shouldTellItAndKeepItsFiles() throws {
        try store.save(makeAnswer(id: "1", secondsAgo: 20), of: currentSession)
        store.setOpen(true, "1")
        defer { store.setOpen(false, "1") }
        // The page has added it, and its next save comes later
        let file = root.appendingPathComponent("some name.txt")
        try Data("some data".utf8).write(to: file)
        let copy = try store.addCopy(of: file, to: "1", of: currentSession)

        testee.didArrive(["8"], of: makeAnswer(id: "2", secondsAgo: 10).attempts[0], owner: currentSession)

        XCTAssertEqual(store.allDrafts(of: currentSession).first?.attempts.first?.otherMessageIDs, ["8"])
        XCTAssertEqual(FileManager.default.fileExists(atPath: store.url(ofCopy: copy, in: "1", of: currentSession).path), true)
    }

    // MARK: - Private helpers

    private final class Sends {
        var started: [String] = []
        var promises: [String: (Result<URLResponse?, Error>) -> Void] = [:]
        var errors: [String: Error] = [:]
        var subscriptions = Set<AnyCancellable>()
    }

    /// In a conversation of its own each time.
    private func sendTwo() throws -> Sends {
        Clock.reset()
        let sends = Sends()
        conversationCount += 1
        let conversationID = "\(conversationCount)"
        for id in ["1", "2"] {
            let draft = makeAnswer(id: id, conversationID: conversationID, secondsAgo: 0)
            try store.save(draft, of: currentSession)
            testee.sendInTurn(draft, in: conversationID, owner: currentSession) {
                sends.started.append(id)
                return Future { sends.promises[id] = $0 }
            }
            .sink(receiveCompletion: { if case .failure(let error) = $0 { sends.errors[id] = error } }, receiveValue: { _ in })
            .store(in: &sends.subscriptions)
        }
        return sends
    }

    private func makeAnswer(id: String, conversationID: String = "42", secondsAgo: TimeInterval) -> MessageDraft {
        let sentAt = Date().addingTimeInterval(-secondsAgo)
        var draft = MessageDraft.make(id: id, session: currentSession, kind: .reply, conversationID: conversationID)
        draft.isSendFailed = true
        draft.lastSentAt = sentAt
        draft.sentContent = draft.content
        draft.attempts = [SendAttempt(
            parameters: .init(subject: "", body: draft.content.text, recipientIDs: ["1"], conversationID: conversationID, bulkMessage: false),
            isAnswer: true,
            startedAt: sentAt
        )]
        return draft
    }

    private func followAnswer(_ status: Int, outcomes: [SendAttempt.Outcome]) throws {
        testee.start(env: environment)
        self.outcomes = outcomes
        var draft = makeDraft(id: "1", secondsAgo: 2)
        // The server gets it, and the page closes
        draft.lastSentAt = Clock.now
        store.setOpen(true, "1")
        try store.save(draft, of: currentSession)
        let error = NSError.refused("some error", by: HTTPURLResponse(url: .make(), statusCode: status, httpVersion: nil, headerFields: nil))
        testee.follow(Future { $0(.failure(error)) }, of: draft, earlier: ([], nil, nil, nil), owner: currentSession)
        store.setOpen(false, "1")
    }

    private func makeDraft(id: String, secondsAgo: TimeInterval) -> MessageDraft {
        let sentAt = Date().addingTimeInterval(-secondsAgo)
        var draft = MessageDraft.make(id: id, session: currentSession)
        draft.isSendFailed = true
        draft.lastSentAt = sentAt
        draft.sentContent = draft.content
        draft.attempts = [SendAttempt(
            parameters: .init(subject: "", body: draft.content.text, recipientIDs: ["1"], bulkMessage: false),
            isAnswer: false,
            startedAt: sentAt
        )]
        return draft
    }
}
