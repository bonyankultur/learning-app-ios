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
@testable import Core
import TestsFoundation
import XCTest

final class MessageDraftWatcherTests: CoreTestCase {

    private var testee: MessageDraftWatcher!
    private var store: MessageDraftStore!
    private var outcomes: [SendAttempt.Outcome] = []
    private var askedOwners: [String] = []
    private var askedTexts: [[String]] = []
    private var root: URL { workingDirectory.appendingPathComponent("MessageDraftWatcherTests", isDirectory: true) }

    override func setUp() {
        super.setUp()
        outcomes = [.notSent]
        askedOwners = []
        askedTexts = []
        store = .init(place: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
        testee = .init(store: store) { [weak self] _, owner, attempts in
            self?.askedOwners.append(owner.userID)
            self?.askedTexts.append(attempts.map(\.parameters.body))
            return Just(self?.outcomes ?? []).setFailureType(to: Error.self).eraseToAnyPublisher()
        }
    }

    override func tearDown() {
        testee = nil
        store = nil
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

    // MARK: - Private helpers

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
