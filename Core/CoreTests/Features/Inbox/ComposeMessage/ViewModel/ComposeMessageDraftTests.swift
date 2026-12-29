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

final class ComposeMessageDraftTests: CoreTestCase {

    private static let testData = (
        text: "some text",
        subject: "some subject",
        recipient: Recipient(id: "1", name: "name 1", avatarURL: nil),
        guardian: Recipient(id: "4", name: "guardian 4", avatarURL: nil)
    )
    private lazy var testData = Self.testData

    private var testee: ComposeMessageViewModel!
    private var interactor: DraftInteractorMock!
    private var settings: DraftSettingsInteractorMock!
    private var store: MessageDraftStore!
    private var watcher: MessageDraftWatcher!
    private let processManager = MockProcessManager()
    private let familyInteractor = FamilyInteractorStub()
    private let groupInteractor = GroupReceiversInteractorMock()
    private let sendCenter = FamilySendCenter()
    private var root: URL { workingDirectory.appendingPathComponent("ComposeMessageDraftTests", isDirectory: true) }

    override func setUp() {
        super.setUp()
        store = .init(place: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
        watcher = .init(store: store, processManager: processManager) { _, _, _ in Empty().eraseToAnyPublisher() }
        settings = .init()
        open(.init(fromType: .new))
    }

    override func tearDown() {
        testee = nil
        interactor = nil
        settings = nil
        store = nil
        watcher = nil
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    // MARK: - Save

    func test_draft_whenThePersonHasWrittenNothing_shouldNotBeSaved() {
        open(.init(fieldsContents: .init(selectedRecipients: [testData.recipient], subjectText: testData.subject)))

        leaveTheApp()

        XCTAssertEqual(waitingDrafts.count, 0)
        XCTAssertEqual(testee.canCloseAtOnce, true)
    }

    func test_draft_whenTheAppGoesToTheBackground_shouldBeSavedAsItIs() {
        write()
        testee.sendIndividual = true

        leaveTheApp()

        let draft = waitingDrafts.first
        XCTAssertEqual(draft?.content.text, testData.text)
        XCTAssertEqual(draft?.content.subject, testData.subject)
        XCTAssertEqual(draft?.content.recipients, [testData.recipient])
        XCTAssertEqual(draft?.isIndividual, true)
        XCTAssertEqual(draft?.isSendFailed, false)
    }

    func test_draft_shouldBeSavedAShortTimeAfterTheLastChange() {
        write()
        XCTAssertEqual(waitingDrafts.count, 0)

        waitUntil(5) { waitingDrafts.count == 1 }

        XCTAssertEqual(waitingDrafts.first?.content.text, testData.text)
    }

    func test_draft_whenThePersonWritesWithoutAPause_shouldBeSavedNowAndThen() {
        addTeardownBlock { Clock.reset() }
        write()
        Clock.mockNow(Date().addingTimeInterval(11))

        testee.bodyText = "some more text"
        waitUntil(0.9) { waitingDrafts.count == 1 }

        XCTAssertEqual(waitingDrafts.first?.content.text, "some more text")
    }

    func test_draft_whenThePersonTakesAllAway_shouldBeDeleted() {
        testee.bodyText = testData.text
        leaveTheApp()
        XCTAssertEqual(waitingDrafts.count, 1)

        testee.bodyText = ""
        leaveTheApp()

        XCTAssertEqual(waitingDrafts.count, 0)
    }

    func test_draft_afterALogout_shouldNotComeBack() {
        write()
        environment.currentSession = nil

        leaveTheApp()

        XCTAssertEqual(waitingDrafts.count, 0)
    }

    // MARK: - Send

    func test_draft_whileTheMessageIsSent_shouldSayThatNobodyKnows() {
        write()

        // WHEN the server has not answered yet, as when the app is killed now
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(waitingDrafts.first?.isSendFailed, true)
        XCTAssertEqual(waitingDrafts.first?.attempts.count, 1)

        // WHEN the server has taken it
        interactor.answer(nil)
        // THEN
        XCTAssertEqual(waitingDrafts.count, 0)
        XCTAssertEqual(store.drafts(of: currentSession).count, 0)
    }

    func test_draft_whenTheMessageNeverLeftThePhone_shouldHaveNoOpenAttempt() {
        write()

        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.cannotFindHost))

        XCTAssertEqual(waitingDrafts.first?.isSendFailed, true)
        XCTAssertEqual(waitingDrafts.first?.attempts.count, 0)
    }

    func test_send_whenTheServerFailsAndDoesNotHaveIt_shouldSayNotSentAtOnce() {
        write()
        interactor.outcomes = [.notSent]

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(makeAnswer(500))
        // THEN
        XCTAssertEqual(interactor.lookCount, 1)
        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(testee.isShowingNoAnswerAlert, false)
        XCTAssertEqual(testee.isReadOnly, false)
        XCTAssertEqual(testee.bodyText, testData.text)
        XCTAssertEqual(waitingDrafts.map(\.state), [.notSent])
        XCTAssertEqual(waitingDrafts.first?.attempts.count, 0)

        // WHEN the person tries again
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(nil)
        // THEN
        XCTAssertEqual(interactor.sendCount, 2)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    func test_send_whenTheServerFailsButHasIt_shouldBeSent() {
        write()
        interactor.outcomes = [.sent]

        testee.didTapSend.accept(WeakViewController())
        interactor.answer(makeAnswer(500))

        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(testee.isShowingErrorDialog, false)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    func test_send_whenTheServerFailsAndDoesNotAnswerTheQuestion_shouldWaitAsAlways() {
        write()
        interactor.outcomes = []

        testee.didTapSend.accept(WeakViewController())
        interactor.answer(makeAnswer(500))

        XCTAssertEqual(testee.isShowingNoAnswerAlert, true)
        XCTAssertEqual(testee.isShowingErrorDialog, false)
        XCTAssertEqual(waitingDrafts.map(\.state), [.waiting])
    }

    func test_send_whenAComputerOnTheWayFails_shouldWaitAsAlways() {
        write()
        interactor.outcomes = [.notSent]

        testee.didTapSend.accept(WeakViewController())
        interactor.answer(makeAnswer(503))

        XCTAssertEqual(testee.isShowingNoAnswerAlert, true)
        XCTAssertEqual(testee.isShowingErrorDialog, false)
        XCTAssertEqual(waitingDrafts.map(\.state), [.waiting])
    }

    func test_send_whenTheServerFailsAfterAnOlderTryWithoutAnAnswer_shouldStillAskTheNextTime() {
        addTeardownBlock { Clock.reset() }
        write()
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        Clock.mockNow(Date().addingTimeInterval(601))
        interactor.outcomes = [.notSent]

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(makeAnswer(500))
        // THEN the older one is still open
        XCTAssertEqual(interactor.sendCount, 2)
        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(waitingDrafts.first?.attempts.map(\.sendCount), [nil])
        interactor.outcomes = [.sent]
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(interactor.sendCount, 2)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    private func makeAnswer(_ status: Int) -> NSError {
        .refused("some error", by: HTTPURLResponse(url: .make(), statusCode: status, httpVersion: nil, headerFields: nil))
    }

    func test_openedDraft_whenItHasAnOpenAttempt_shouldAskTheServerFirst() {
        write()
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        openWaitingDraft()
        interactor.outcomes = [.sent]

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(interactor.lookCount, 1)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    // MARK: - Page while a message is sent

    func test_sending_shouldKeepThePageForReading() {
        write()

        testee.didTapSend.accept(WeakViewController())
        testee.didTapCancel.accept(WeakViewController())

        XCTAssertEqual(testee.isSending, true)
        XCTAssertEqual(testee.isReadOnly, true)
        XCTAssertEqual(testee.isSendSlow, false)
        XCTAssertEqual(testee.canCloseAtOnce, false)
        XCTAssertEqual(testee.isShowingCancelDialog, false)
        XCTAssertEqual(interactor.isReleased, false)
    }

    func test_didRemoveRecipient_whileTheMessageGoesOut_shouldDoNothing() {
        write()

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        testee.didRemoveRecipient.accept(testData.recipient)
        // THEN
        XCTAssertEqual(testee.recipients, [testData.recipient])

        // WHEN it did not go out
        interactor.answer(URLError(.cannotFindHost))
        testee.didRemoveRecipient.accept(testData.recipient)
        // THEN
        XCTAssertEqual(testee.recipients, [])
    }

    func test_barTitle_shouldSayWhenItTakesLong() {
        XCTAssertEqual(testee.barTitle, nil)
        open(.init(fromType: .new), timeUntilSlow: 0)
        write()

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(testee.barTitle, "Sending…")
        XCTAssertEqual(testee.barSubtitle, nil)

        // WHEN the server has not answered for some time
        waitUntil(5) { testee.isSendSlow }
        // THEN
        XCTAssertEqual(testee.barTitle, "Sending…")
        XCTAssertEqual(testee.barSubtitle, "This is taking longer than usual.")

        // WHEN it does
        interactor.answer(nil)
        // THEN
        XCTAssertEqual(testee.barTitle, nil)
        XCTAssertEqual(testee.barSubtitle, nil)
    }

    func test_sending_whenThePageHasClosedAndTheMessageArrives_shouldTakeTheDraftAway() {
        sendAndCloseThePage()
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.waiting])

        interactor.answer(nil)

        waitUntil(5) { store.drafts(of: currentSession).isEmpty }
    }

    func test_sending_whenThePageHasClosedAndTheServerRefuses_shouldSayNotSent() {
        sendAndCloseThePage()

        interactor.answer(NSError.instructureError("some error", code: HttpError.badRequest))

        waitUntil(5) { store.drafts(of: currentSession).map(\.state) == [.notSent] }
        XCTAssertEqual(store.drafts(of: currentSession).first?.attempts.count, 0)
        XCTAssertEqual(store.drafts(of: currentSession).first?.content.text, testData.text)
        // Nothing comes to a page that is gone
        XCTAssertEqual(testee.isShowingErrorDialog, false)
    }

    func test_sending_whenThePageHasClosedAndNoAnswerComes_shouldWait() {
        sendAndCloseThePage()

        interactor.answer(URLError(.timedOut))
        drainMainQueue()

        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.waiting])
        XCTAssertEqual(interactor.lookCount, 0)
        XCTAssertEqual(testee.isShowingNoAnswerAlert, false)
    }

    func test_sending_whenThePersonHasOpenedTheDraftAgain_shouldNotTakeItAway() {
        sendAndCloseThePage()
        let firstInteractor = interactor
        openWaitingDraft()

        firstInteractor?.answer(nil)
        drainMainQueue()

        XCTAssertEqual(waitingDrafts.count, 1)
    }

    func test_sending_whenNothingCanBeSaved_shouldNotLetThePersonClose() throws {
        try fillThePhone()
        write()
        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isSendSlow }

        testee.didTapCancel.accept(WeakViewController())

        XCTAssertEqual(testee.canCloseAtOnce, false)
        XCTAssertEqual(testee.isShowingSaveErrorAlert, true)
        XCTAssertEqual(interactor.isReleased, false)
    }

    func test_openedDraft_whenTheServerRefusesItMeanwhile_shouldSayItAndLetThePersonGoOn() {
        sendAndCloseThePage()
        let firstInteractor = interactor
        openWaitingDraft()
        testee.pageDidAppear(WeakViewController())
        XCTAssertEqual(testee.isWaitingForAnswer, true)
        XCTAssertEqual(testee.isReadOnly, true)

        // WHEN
        firstInteractor?.answer(NSError.instructureError("some error", code: HttpError.badRequest))
        waitUntil(5) { !testee.isWaitingForAnswer }
        // THEN
        XCTAssertEqual(testee.isWaitingForAnswer, false)
        XCTAssertEqual(testee.isReadOnly, false)
        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(testee.bodyText, testData.text)

        // WHEN the page saves it
        testee.bodyText = "other text"
        leaveTheApp()
        // THEN the refused send does not come back
        XCTAssertEqual(waitingDrafts.map(\.state), [.notSent])
        XCTAssertEqual(waitingDrafts.first?.attempts.count, 0)

        // WHEN
        testee.errorAlert.notifyCompletion(isConfirmed: true)
        // THEN it goes out at once, because there is nothing to ask the server about
        XCTAssertEqual(interactor.lookCount, 0)
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(interactor.parameters?.body, "other text")
    }

    func test_openedDraft_whenTheServerRefusesItDuringANewPress_shouldNotSayThatItWaits() {
        sendAndCloseThePage()
        let firstInteractor = interactor
        openWaitingDraft()
        testee.pageDidAppear(WeakViewController())
        let outcomeAnswer = PassthroughSubject<[SendAttempt.Outcome], Error>()
        interactor.outcomeAnswer = outcomeAnswer
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(testee.isSending, true)

        // WHEN
        firstInteractor?.answer(NSError.instructureError("some error", code: HttpError.badRequest))
        waitUntil(5) { store.allDrafts(of: currentSession).map(\.state) == [.notSent] }
        drainMainQueue()
        outcomeAnswer.send([.notSent])
        // THEN
        XCTAssertEqual(testee.isShowingNoAnswerAlert, false)
        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(testee.isWaitingForAnswer, false)
        XCTAssertEqual(testee.isReadOnly, false)
        leaveTheApp()
        XCTAssertEqual(waitingDrafts.map(\.state), [.notSent])
        XCTAssertEqual(waitingDrafts.first?.attempts.count, 0)
    }

    func test_openedDraft_whenBothSendsAreRefused_shouldNotGoBackToTheFirst() throws {
        sendAndCloseThePage()
        openWaitingDraft()
        testee.pageDidAppear(WeakViewController())
        interactor.outcomes = [.notSent]
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(testee.isShowingNoAnswerAlert, true)

        // WHEN the watcher has written the first refusal, and the page has not heard it yet
        var refused = try XCTUnwrap(waitingDrafts.first)
        (refused.attempts, refused.sentContent, refused.lastSentAt) = ([], nil, nil)
        try store.updateAttempts(of: refused, of: currentSession)
        testee.sendAnywayButtonDidTap()
        XCTAssertEqual(interactor.sendCount, 1)
        interactor.answer(NSError.instructureError("some error", code: HttpError.badRequest))
        // THEN
        XCTAssertEqual(testee.isWaitingForAnswer, false)
        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(waitingDrafts.map(\.state), [.notSent])
        XCTAssertEqual(waitingDrafts.first?.attempts.count, 0)
    }

    func test_openedDraft_whenTheServerRefusesItDuringAQuestion_shouldShowNoSecondOne() {
        sendAndCloseThePage()
        let firstInteractor = interactor
        openWaitingDraft()
        testee.pageDidAppear(WeakViewController())
        interactor.outcomes = [.notSent]
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(testee.isShowingNoAnswerAlert, true)

        // WHEN
        firstInteractor?.answer(NSError.instructureError("some error", code: HttpError.badRequest))
        waitUntil(5) { !testee.isWaitingForAnswer }
        // THEN
        XCTAssertEqual(testee.isShowingErrorDialog, false)
        testee.sendAnywayButtonDidTap()
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(waitingDrafts.first?.attempts.map(\.sendCount), [nil])
    }

    func test_openedDraft_whenAFileIsOpen_shouldSayThatItWasRefusedAfterTheFileIsClosed() {
        sendAndCloseThePage()
        let firstInteractor = interactor
        openWaitingDraft()
        let page = UIViewController()
        window.rootViewController = page
        testee.pageDidAppear(WeakViewController(page))
        page.present(UIViewController(), animated: false)
        waitUntil(5, shouldFail: true) { page.presentedViewController != nil }

        // WHEN
        firstInteractor?.answer(NSError.instructureError("some error", code: HttpError.badRequest))
        waitUntil(5) { !testee.isWaitingForAnswer }
        // THEN
        XCTAssertEqual(testee.isShowingErrorDialog, false)

        // WHEN
        page.dismiss(animated: false)
        waitUntil(5) { testee.isShowingErrorDialog }
        // THEN
        XCTAssertEqual(testee.isShowingErrorDialog, true)
    }

    func test_openedDraft_whenOnlyAnOlderSendIsLeft_shouldSayNotSentIfTheServerDidNotHaveThatOne() throws {
        for isKnownMissing in [true, nil] as [Bool?] {
            sendAndCloseThePage()
            openWaitingDraft()
            testee.pageDidAppear(WeakViewController())

            // WHEN the watcher goes back to what was known before the refused send
            var refused = try XCTUnwrap(waitingDrafts.first)
            refused.lastSentAt = Date().addingTimeInterval(-MessageDraft.waitingTime - 60)
            refused.isKnownMissing = isKnownMissing
            try store.updateAttempts(of: refused, of: currentSession)
            drainMainQueue()
            // THEN
            XCTAssertEqual(testee.isWaitingForAnswer, isKnownMissing != true)
            XCTAssertEqual(testee.isShowingErrorDialog, isKnownMissing == true)
            store.removeUnsentWork(of: currentSession)
        }
    }

    func test_openedDraft_whenTheOtherQuestionOrListIsClosed_shouldThenSayThatItWasRefused() {
        let cases: [(open: () -> Void, close: () -> Void)] = [
            ({ self.testee.didTapSend.accept(WeakViewController()) }, { self.testee.isShowingSendAgainDialog = false }),
            ({ self.testee.isShowingDeleteDialog = true }, { self.testee.isShowingDeleteDialog = false }),
            ({ self.testee.openedList = .init(recipient: nil) }, { self.testee.openedList = nil }),
            (
                { self.testee.families.openedFamily = PupilFamily(pupil: self.testData.recipient, guardians: [], hasLogin: true) },
                { self.testee.families.openedFamily = nil }
            )
        ]
        for (index, step) in cases.enumerated() {
            sendAndCloseThePage()
            let firstInteractor = interactor
            openWaitingDraft()
            testee.pageDidAppear(WeakViewController())
            // Something is there, and it is not clear if it is this message
            interactor.outcomes = [.unclear]
            step.open()
            firstInteractor?.answer(NSError.instructureError("some error", code: HttpError.badRequest))
            waitUntil(5) { !testee.isWaitingForAnswer }
            XCTAssertEqual(testee.isShowingErrorDialog, false, "\(index)")

            // WHEN
            step.close()
            waitUntil(5) { testee.isShowingErrorDialog }
            // THEN
            XCTAssertEqual(testee.isShowingErrorDialog, true, "\(index)")
            XCTAssertEqual(interactor.sendCount, 0, "\(index)")
            store.removeUnsentWork(of: currentSession)
        }
    }

    /// The server has not answered yet.
    private func sendAndCloseThePage() {
        open(.init(fromType: .new), timeUntilSlow: 0)
        write()
        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isSendSlow }
        XCTAssertEqual(testee.canCloseAtOnce, true)

        testee.didTapCancel.accept(WeakViewController())

        XCTAssertEqual(interactor.isReleased, true)
    }

    func test_answer_onItsOwnPage_shouldHaveBackgroundTimeUntilTheResult() {
        open(.init(fromType: .reply(conversation: .make(from: .make(messages: [.make()])))))
        testee.bodyText = testData.text

        testee.didTapSend.accept(WeakViewController())

        XCTAssertNotNil(interactor.answeredParameters)
        XCTAssertEqual(processManager.backgroundActivityRequestCount, 1)
        let hasReturned = expectation(description: "The thread is free")
        processManager.startActivity { hasReturned.fulfill() }
        interactor.answer(nil)
        wait(for: [hasReturned], timeout: 5)
    }

    // MARK: - Change of user

    func test_willCloseForAnotherUser_shouldKeepTheMessageAsAClosedDraft() {
        write()
        XCTAssertEqual(testee.isSavedAsDraft, true)
        XCTAssertEqual(waitingDrafts.first?.content.text, testData.text)

        // WHEN
        testee.bodyText = "some more text"
        testee.willCloseForAnotherUser()
        // THEN
        XCTAssertEqual(store.drafts(of: currentSession).map(\.content.text), ["some more text"])
        XCTAssertEqual(interactor.isReleased, true)
    }

    func test_willCloseForAnotherUser_whileTheMessageIsSent_shouldWaitForTheAnswer() {
        write()
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(testee.isSavedAsDraft, true)

        // WHEN
        testee.willCloseForAnotherUser()
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.waiting])
        interactor.answer(nil)
        // THEN
        waitUntil(5, shouldFail: true) { store.drafts(of: currentSession).isEmpty }
    }

    func test_isSavedAsDraft_whenThePhoneIsFull_shouldBeFalse() throws {
        try fillThePhone()
        XCTAssertEqual(testee.isSavedAsDraft, true)

        write()

        XCTAssertEqual(testee.isSavedAsDraft, false)
    }

    // MARK: - Wait

    func test_wait_shouldKeepTheMessageOnlyForReading() throws {
        write()
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(waitingDrafts.first?.state, .waiting)
        interactor.outcomes = [.notSent]
        interactor.answer(URLError(.timedOut))
        XCTAssertEqual(testee.isShowingNoAnswerAlert, true)

        // WHEN
        testee.waitButtonDidTap(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.isReleased, true)
        XCTAssertEqual(store.drafts(of: currentSession).first?.state, .waiting)

        // WHEN the person opens it
        openWaitingDraft()
        interactor.outcomes = [.notSent]
        // THEN
        XCTAssertEqual(testee.isWaitingForAnswer, true)
        XCTAssertEqual(testee.sendButtonActive, true)
        XCTAssertEqual(testee.canCloseAtOnce, true)

        // WHEN the person wants to send it all the same
        testee.didTapSend.accept(WeakViewController())
        // THEN the same warning comes first
        XCTAssertEqual(testee.isShowingNoAnswerAlert, true)
        XCTAssertEqual(interactor.sendCount, 0)
        testee.sendAnywayButtonDidTap()
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(waitingDrafts.first?.attempts.map(\.sendCount), [2])
    }

    func test_maybeSent_shouldSendAgainWithoutASecondQuestionButOnlyOnce() {
        addTeardownBlock { Clock.reset() }
        write()
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        Clock.mockNow(Date().addingTimeInterval(MessageDraft.waitingTime + 1))

        // WHEN
        openWaitingDraft()
        interactor.outcomes = [.unclear]
        // THEN
        XCTAssertEqual(testee.isMaybeSent, true)
        XCTAssertEqual(testee.isReadOnly, true)
        XCTAssertEqual(testee.canCloseAtOnce, true)

        // WHEN
        testee.sendAgainButtonDidTap(WeakViewController())
        // THEN the page has said already that it can be there
        XCTAssertEqual(interactor.lookCount, 1)
        XCTAssertEqual(testee.isShowingSendAgainDialog, false)
        XCTAssertEqual(interactor.sendCount, 1)

        // WHEN there is no clear answer once more
        interactor.answer(URLError(.timedOut))
        // THEN the app does not send by itself
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(testee.isShowingSendAgainDialog, true)
    }

    func test_maybeSent_whenTheMessageIsThere_shouldNotSendItAgain() {
        addTeardownBlock { Clock.reset() }
        write()
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        Clock.mockNow(Date().addingTimeInterval(MessageDraft.waitingTime + 1))
        openWaitingDraft()
        interactor.outcomes = [.sent]

        testee.sendAgainButtonDidTap(WeakViewController())

        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    func test_maybeSent_whenBothTextsAreThere_shouldNotSendAgain() {
        addTeardownBlock { Clock.reset() }
        write()
        sendWithoutAnswer()
        testee.bodyText = "other text"
        sendWithoutAnswer()
        Clock.mockNow(Date().addingTimeInterval(MessageDraft.waitingTime + 1))
        openWaitingDraft()
        interactor.outcomes = [.sent, .sent]

        testee.sendAgainButtonDidTap(WeakViewController())

        XCTAssertEqual(interactor.lookCount, 1)
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    func test_maybeSent_whenItsFilesAreNotBackYet_shouldNotSendWithoutThem() throws {
        addTeardownBlock { Clock.reset() }
        let file = try makeFile()
        file.id = "some id"
        interactor.attachments.send([file])
        write()
        sendWithoutAnswer()
        Clock.mockNow(Date().addingTimeInterval(MessageDraft.waitingTime + 1))
        openWaitingDraft()
        XCTAssertEqual(testee.isMaybeSent, true)

        // WHEN
        testee.sendAgainButtonDidTap(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.lookCount, 0)
        XCTAssertEqual(interactor.sendCount, 0)

        // WHEN they are
        interactor.outcomes = [.unclear]
        interactor.attachments.send([file])
        testee.sendAgainButtonDidTap(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.sendCount, 1)
    }

    func test_state_ofADraft() {
        addTeardownBlock { Clock.reset() }
        write()
        leaveTheApp()
        XCTAssertEqual(waitingDrafts.first?.state, .draft)

        // WHEN no answer comes
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        // THEN
        XCTAssertEqual(waitingDrafts.first?.state, .waiting)

        // WHEN it is no longer expected, and nobody has asked the server
        Clock.mockNow(Date().addingTimeInterval(MessageDraft.waitingTime + 1))
        // THEN
        XCTAssertEqual(waitingDrafts.first?.state, .maybeSent)

        // WHEN the text is another one, that was never sent
        Clock.reset()
        testee.bodyText = "other text"
        leaveTheApp()
        // THEN
        XCTAssertEqual(waitingDrafts.first?.state, .notSent)
    }

    func test_attempts_shouldEndWithTheOneOfTheLastSend() {
        // WHEN two texts have no answer
        write()
        sendWithoutAnswer()
        testee.bodyText = "other text"
        sendWithoutAnswer()
        // THEN
        XCTAssertEqual(waitingDrafts.first?.attempts.map(\.parameters.body), [testData.text, "other text"])
        XCTAssertEqual(waitingDrafts.first?.isAsSent, true)

        // WHEN the person goes back to the first one
        testee.bodyText = testData.text
        sendWithoutAnswer()
        // THEN
        XCTAssertEqual(waitingDrafts.first?.attempts.map(\.parameters.body), ["other text", testData.text])

        // WHEN the server refuses a third one: only the older texts can be there
        testee.bodyText = "third text"
        interactor.outcomes = [.notSent, .notSent]
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(NSError.instructureError("some error", code: HttpError.badRequest))
        // THEN
        XCTAssertEqual(waitingDrafts.first?.attempts.count, 2)
        XCTAssertEqual(waitingDrafts.first?.isAsSent, false)
        XCTAssertEqual(waitingDrafts.first?.state, .notSent)
    }

    private func sendWithoutAnswer() {
        interactor.outcomes = waitingDrafts.first?.attempts.map { _ in .notSent } ?? []
        testee.isShowingNoAnswerAlert = false
        testee.didTapSend.accept(WeakViewController())
        if testee.isShowingNoAnswerAlert { testee.sendAnywayButtonDidTap() }
        interactor.answer(URLError(.timedOut))
    }

    // MARK: - Close

    func test_cancel_shouldAskAndDoWhatThePersonChooses() {
        write()

        // WHEN
        testee.didTapCancel.accept(WeakViewController())
        // THEN
        XCTAssertEqual(testee.isShowingCancelDialog, true)
        XCTAssertEqual(testee.canCloseAtOnce, false)

        // WHEN the person saves it
        testee.saveDraftButtonDidTap(WeakViewController())
        // THEN
        XCTAssertEqual(store.drafts(of: currentSession).count, 1)
        XCTAssertEqual(interactor.isReleased, true)
        XCTAssertEqual(interactor.isCancelled, false)

        // WHEN the person deletes it later
        openWaitingDraft()
        testee.deleteDraftButtonDidTap(WeakViewController())
        // THEN
        XCTAssertEqual(store.drafts(of: currentSession).count, 0)
        XCTAssertEqual(interactor.isCancelled, true)
    }

    func test_delete_whenTheMessageCanHaveArrived_shouldLeaveItsFilesOnTheServer() {
        write()
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))

        testee.deleteDraftButtonDidTap(WeakViewController())

        XCTAssertEqual(store.drafts(of: currentSession).count, 0)
        XCTAssertEqual(interactor.isCancelled, false)
        XCTAssertEqual(interactor.isReleased, true)
    }

    func test_cancel_whenAnOpenedDraftIsNotChanged_shouldCloseAndKeepIt() {
        write()
        leaveTheApp()
        openWaitingDraft()

        testee.didTapCancel.accept(WeakViewController())

        XCTAssertEqual(testee.isShowingCancelDialog, false)
        XCTAssertEqual(store.drafts(of: currentSession).count, 1)
    }

    func test_openedDraft_ofAnEarlierVersion_shouldGetANewDateOnlyWhenThePersonChangesIt() throws {
        let date = Date.make(year: 2025, month: 9, day: 15)
        let draft = MessageDraft.make(session: currentSession, changedAt: date, content: .init(recipients: [testData.recipient], text: testData.text))
        XCTAssertEqual(draft.addedGuardianIDs, nil)
        try store.save(draft, of: currentSession)
        openWaitingDraft()

        // WHEN the person only looks at it
        leaveTheApp()
        // THEN
        XCTAssertEqual(waitingDrafts.map(\.changedAt), [date])

        // WHEN
        testee.bodyText = "other text"
        leaveTheApp()
        // THEN
        XCTAssertEqual(waitingDrafts.map(\.content.text), ["other text"])
        XCTAssertEqual(waitingDrafts.map { $0.changedAt > date }, [true])
    }

    func test_openedDraft_whenAFileIsReplacedByOneWithTheSameName_shouldGetANewDate() throws {
        let dates = mockTheTimeOfADraft()
        write()
        let file = try makeFile()
        interactor.attachments.send([file])
        leaveTheApp()

        // WHEN the person only looks at it
        Clock.mockNow(dates.opened)
        openWaitingDraft(restoredFile: file)
        interactor.attachments.send([file])
        leaveTheApp()
        // THEN
        XCTAssertEqual(waitingDrafts.map(\.changedAt), [dates.written])

        // WHEN
        interactor.attachments.send([try makeFile()])
        leaveTheApp()
        // THEN
        XCTAssertEqual(waitingDrafts.map(\.changedAt), [dates.opened])
        XCTAssertEqual(waitingDrafts.first?.attachments.count, 1)
    }

    func test_openedDraft_whenItGoesToTheRestOfTheFamilies_shouldGetANewDate() {
        let dates = mockTheTimeOfADraft()
        openPageOfTeacherWithTwoFamilies(timeUntilSlow: 0)
        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isSendSlow }
        testee.didTapCancel.accept(WeakViewController())
        interactor.answer(nil)
        interactor.answer(NSError.instructureError("some error", code: HttpError.badRequest))
        XCTAssertEqual(waitingDrafts.first?.deliveries?.map(\.state), [.sent, .waiting])

        // WHEN the teacher only looks at it
        Clock.mockNow(dates.opened)
        openWaitingDraft()
        leaveTheApp()
        // THEN
        XCTAssertEqual(waitingDrafts.map(\.changedAt), [dates.written])

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(waitingDrafts.map(\.changedAt), [dates.opened])
    }

    private func mockTheTimeOfADraft() -> (written: Date, opened: Date) {
        let dates = (written: Date.make(year: 2025, month: 9, day: 15), opened: Date.make(year: 2025, month: 9, day: 20))
        Clock.mockNow(dates.written)
        addTeardownBlock { Clock.reset() }
        return dates
    }

    // MARK: - Guardians

    func test_guardians_shouldGetTheMessageOfTheTeacherInTheSameConversation() {
        environment.app = .teacher
        let guardian = Recipient(id: "4", name: "guardian 4", avatarURL: nil)
        familyInteractor.receivers = FamilyReceivers(
            families: [PupilFamily(pupil: testData.recipient, guardians: [guardian], hasLogin: false)],
            teachers: [],
            others: []
        )
        open(.init(fieldsContents: .init(selectedContext: .init(name: "some name", context: .course("42")))))
        write()
        testee.sendIndividual = true

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.parameters?.recipientIDs.sorted(), ["1", "4"])
        XCTAssertEqual(interactor.parameters?.bulkMessage, false)
    }

    func test_guardians_whenTheyCannotBeFound_shouldLetTheMessageWait() {
        environment.app = .teacher
        open(.init(fieldsContents: .init(selectedContext: .init(name: "some name", context: .course("42")))))
        write()

        XCTAssertEqual(testee.families.state, .failed)
        XCTAssertEqual(testee.sendButtonActive, false)
        // The teacher can leave the page at once
        waitUntil(0.9) { waitingDrafts.count == 1 }
        XCTAssertEqual(waitingDrafts.first?.content.text, testData.text)
    }

    func test_guardians_whenThePupilHasALogin_shouldNotGetTheMessage() {
        openPageWithAFilledInFamily()
        testee.bodyText = testData.text

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(interactor.parameters?.recipientIDs, ["1"])
    }

    func test_guardians_whenTheTeacherOnlyAddsOne_shouldBeAChangeThatTheDraftKeeps() {
        openPageWithAFilledInFamily()
        // WHEN the teacher has changed nothing
        leaveTheApp()
        // THEN
        XCTAssertEqual(testee.canCloseAtOnce, true)
        XCTAssertEqual(waitingDrafts.count, 0)

        // WHEN
        addGuardian(testData.guardian)
        // THEN
        XCTAssertEqual(testee.canCloseAtOnce, false)
        XCTAssertEqual(testee.isSavedAsDraft, true)
        XCTAssertEqual(waitingDrafts.first?.addedGuardianIDs, ["1": ["4"]])

        // WHEN another person has used the phone, and the teacher opens the draft again and only looks at it
        testee.willCloseForAnotherUser()
        openWaitingDraft()
        XCTAssertEqual(testee.canCloseAtOnce, true)
        testee.willCloseForAnotherUser()
        openWaitingDraft()
        // THEN the guardian still gets it
        XCTAssertEqual(testee.families.targets.map(\.receiverIDs), [["1", "4"]])
        testee.bodyText = testData.text
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(interactor.parameters?.recipientIDs.sorted(), ["1", "4"])
    }

    func test_guardians_whenThePupilIsTakenAwayToo_shouldNotLeaveAnEmptyDraft() {
        openPageWithAFilledInFamily(isFilledIn: false)
        testee.selectedRecipients.send([testData.recipient])
        addGuardian(testData.guardian)
        XCTAssertEqual(testee.isSavedAsDraft, true)
        XCTAssertEqual(waitingDrafts.count, 1)

        testee.selectedRecipients.send([])
        leaveTheApp()

        XCTAssertEqual(testee.canCloseAtOnce, true)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    func test_guardians_whenThePupilIsTakenOutAndComesBack_shouldBeForgotten() {
        openPageWithAFilledInFamily()
        addGuardian(testData.guardian)

        testee.didRemoveRecipient.accept(testData.recipient)
        testee.didSelectRecipient.accept(testData.recipient)

        XCTAssertEqual(testee.families.targets.map(\.receiverIDs), [["1"]])
    }

    func test_guardians_whenTheTeacherChoosesACourse_shouldBeForgotten() {
        openPageWithAFilledInFamily()
        addGuardian(testData.guardian)

        testee.courseDidSelect(selectedContext: .init(name: "some name", context: .course("42")), viewController: WeakViewController())
        testee.didSelectRecipient.accept(testData.recipient)

        XCTAssertEqual(testee.families.targets.map(\.receiverIDs), [["1"]])
    }

    func test_guardians_inADraftOfAnOlderVersion_shouldStayAsTheTeacherSawThem() throws {
        try openDraftOfAnOlderVersion()

        XCTAssertEqual(testee.families.targets.map(\.receiverIDs), [["1", "5"]])
        XCTAssertEqual(testee.canCloseAtOnce, true)

        // WHEN the teacher writes more, and opens it again
        testee.bodyText = "some other text"
        XCTAssertEqual(testee.isSavedAsDraft, true)
        XCTAssertEqual(waitingDrafts.first?.addedGuardianIDs, ["1": ["5"]])
        openWaitingDraft()
        // THEN
        XCTAssertEqual(testee.families.targets.map(\.receiverIDs), [["1", "5"]])
    }

    func test_guardians_inADraftOfAnOlderVersionWithoutTheInternet_shouldStillStay() throws {
        openPageWithAFilledInFamily()
        let receivers = familyInteractor.receivers
        try openDraftOfAnOlderVersion(isOffline: true)
        let other = Recipient(id: "2", name: "name 2", avatarURL: nil)

        // WHEN the teacher chooses one more pupil, and the page closes before the server has answered
        testee.didSelectRecipient.accept(other)
        XCTAssertEqual(testee.isSavedAsDraft, true)
        familyInteractor.receivers = receivers
        familyInteractor.receivers?.families.append(PupilFamily(pupil: other, guardians: [testData.guardian], hasLogin: true))
        openWaitingDraft()
        // THEN the new one comes without guardians
        XCTAssertEqual(testee.families.targets.map(\.receiverIDs), [["1", "5"], ["2"]])
    }

    func test_guardians_whenAPupilWithAnUnknownLoginHasJoinedTheGroup_shouldStopOnce() {
        openPageOfTeacherWithAGroup(of: ["2"])
        familyInteractor.receivers = makeReceivers(ofGroupWith: ["2"])
        familyInteractor.receivers?.families.append(PupilFamily(pupil: testData.recipient, guardians: [testData.guardian], hasLogin: nil))

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertNotNil(testee.families.unknownLoginText)

        // WHEN the teacher has seen it
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(testee.deliveries?.map(\.target.receiverIDs), [["2"], ["1"]])
    }

    func test_group_whenSomebodyHasJoinedWhomThePageHasNotShown_shouldStopOnce() {
        openPageOfTeacherWithAGroup(of: ["2"])
        familyInteractor.receivers = makeReceivers(ofGroupWith: ["2"])
        familyInteractor.receivers?.families.append(PupilFamily(pupil: testData.recipient, guardians: [testData.guardian], hasLogin: false))
        familyInteractor.receivers?.pupilIDsByGroup = ["7": ["1", "2"]]

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.isSending, false)
        XCTAssertEqual(testee.families.grownGroupText, "The group has changed, so the message is not sent yet. See who gets it, and then send it.")
        XCTAssertEqual(testee.families.hasStatus, true)
        XCTAssertEqual(testee.pillDetail(for: testee.recipients[0]), "2 students + 1 guardian")

        // WHEN one more has come before the next press
        familyInteractor.receivers?.families.append(PupilFamily(pupil: .init(id: "3", name: "name 3", avatarURL: nil), guardians: [], hasLogin: true))
        familyInteractor.receivers?.pupilIDsByGroup = ["7": ["1", "2", "3"]]
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertNotNil(testee.families.grownGroupText)
        XCTAssertEqual(testee.families.stopCount, 2)

        // WHEN the teacher has seen all of them
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertNil(testee.families.grownGroupText)
        XCTAssertEqual(testee.deliveries?.map(\.target.receiverIDs), [["2"], ["1", "4"], ["3"]])
    }

    func test_send_whenTheGuardiansCouldNotBeFound_shouldAskAgainWithRetryInTheMessage() {
        openPageOfTeacherWithAGroup(of: ["2"])
        let receivers = familyInteractor.receivers
        familyInteractor.receivers = nil
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(testee.families.state, .failed)

        // WHEN there is still no network
        testee.errorAlert.notifyCompletion(isConfirmed: true)
        // THEN
        XCTAssertEqual(testee.isSending, false)
        XCTAssertEqual(interactor.sendCount, 0)

        // WHEN the network is back
        familyInteractor.receivers = receivers
        testee.errorAlert.notifyCompletion(isConfirmed: true)
        // THEN
        XCTAssertNil(testee.families.grownGroupText)
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["2"])
    }

    func test_send_whenNobodyKnowsIfThePupilCanReadIt_shouldStopAtTheFirstPress() {
        // With a guardian who does not get it, and without any guardian
        for guardians in [[testData.guardian], []] {
            environment.app = .teacher
            familyInteractor.receivers = FamilyReceivers(
                families: [PupilFamily(pupil: testData.recipient, guardians: guardians, hasLogin: nil)],
                teachers: [],
                others: []
            )
            open(.init(fieldsContents: .init(selectedContext: .init(name: "some name", context: .course("42")))))
            write()

            // WHEN
            testee.didTapSend.accept(WeakViewController())
            // THEN
            XCTAssertEqual(interactor.sendCount, 0)
            XCTAssertEqual(testee.isSending, false)
            XCTAssertEqual(testee.families.stopCount, 1)
            XCTAssertEqual(testee.families.hasStoppedForUnknown, true)

            // WHEN
            testee.didTapSend.accept(WeakViewController())
            // THEN
            XCTAssertEqual(interactor.parameters?.recipientIDs, ["1"])
        }
    }

    func test_send_toGuardiansOfTwoFamilies_shouldMakeTwoConversations() {
        environment.app = .teacher
        let guardians = [testData.guardian, Recipient(id: "5", name: "guardian 5", avatarURL: nil)]
        familyInteractor.receivers = FamilyReceivers(families: [], teachers: [], others: guardians, otherGuardianIDs: ["4", "5"])
        open(.init(fieldsContents: .init(selectedContext: .init(name: "some name", context: .course("42")))))
        write()
        testee.selectedRecipients.send(guardians)
        testee.sendIndividual = false

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(testee.deliveries?.map(\.target.receiverIDs), [["4"], ["5"]])
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["4"])
    }

    private func addGuardian(_ guardian: Recipient) {
        testee.families.openedFamily = testee.families.receivers?.families.first
        testee.families.add(guardian)
    }

    /// The guardian 4 was taken away in it.
    private func openDraftOfAnOlderVersion(isOffline: Bool = false) throws {
        openPageWithAFilledInFamily()
        testee.bodyText = testData.text
        XCTAssertEqual(testee.isSavedAsDraft, true)
        testee.willCloseForAnotherUser()
        var draft = try XCTUnwrap(waitingDrafts.first)
        draft.addedGuardianIDs = nil
        draft.removedGuardianIDs = ["1": ["4"]]
        try store.save(draft, of: currentSession)
        if isOffline { familyInteractor.receivers = nil }
        openWaitingDraft()
    }

    private func openPageWithAFilledInFamily(isFilledIn: Bool = true) {
        environment.app = .teacher
        let guardians = [testData.guardian, Recipient(id: "5", name: "guardian 5", avatarURL: nil)]
        familyInteractor.receivers = FamilyReceivers(
            families: [PupilFamily(pupil: testData.recipient, guardians: guardians, hasLogin: true)],
            teachers: [],
            others: []
        )
        open(.init(fieldsContents: .init(
            selectedContext: .init(name: "some name", context: .course("42")),
            selectedRecipients: isFilledIn ? [testData.recipient] : []
        )))
    }

    func test_familyAnswer_shouldIncludeAGuardianWhoMissedTheMessageOnlyIfItIsTheirPupil() {
        // The guardian 4 has written, and has not reached 5 and 6
        let conversation = Conversation.make(from: .make(
            id: "42",
            participants: [
                .make(id: "1", common_courses: ["42": ["StudentEnrollment"]]),
                .make(id: "4", common_courses: ["42": ["ObserverEnrollment"]]),
                .make(id: "5", common_courses: ["42": ["ObserverEnrollment"]]),
                .make(id: "6", common_courses: ["42": ["ObserverEnrollment"]])
            ],
            audience: ["1", "4", "5", "6"],
            context_code: "course_42",
            messages: [.make(author_id: "4", participating_user_ids: ["1", "4", "7"])]
        ))
        let options = { ComposeMessageOptions(fromType: .reply(conversation: conversation), reader: .teacher) }

        // WHEN 6 belongs to another family
        familyInteractor.guardianIDs = ["1": ["4", "5"]]
        open(options())
        // THEN
        XCTAssertEqual(testee.recipients.flatMap(\.ids), ["1", "4", "5"])
        XCTAssertEqual(testee.canCloseAtOnce, true)

        // WHEN nobody knows
        familyInteractor.guardianIDs = nil
        open(options())
        // THEN
        XCTAssertEqual(testee.recipients.flatMap(\.ids), ["1", "4"])
    }

    func test_answer_shouldGoOnlyToThoseWhoAreInTheConversation() {
        environment.app = .teacher
        // The conversation of before has the guardian in it, and the new one has the pupil alone
        for ids in [["1", "4"], ["1"]] {
            for hasLogin in [true, false, nil] {
                familyInteractor.receivers = FamilyReceivers(
                    families: [PupilFamily(pupil: testData.recipient, guardians: [testData.guardian], hasLogin: hasLogin)],
                    teachers: [],
                    others: []
                )
                let conversation = Conversation.make(from: .make(
                    id: "42",
                    participants: ids.map { .make(id: $0, common_courses: ["42": [$0 == "1" ? "StudentEnrollment" : "ObserverEnrollment"]]) },
                    audience: ids,
                    context_code: "course_42",
                    messages: [.make(author_id: "1", participating_user_ids: ids.map { ID($0) } + ["7"])]
                ))

                open(ComposeMessageOptions(fromType: .reply(conversation: conversation), reader: .teacher))

                XCTAssertEqual(testee.recipients.flatMap(\.ids).sorted(), ids)
                XCTAssertEqual(testee.families.state, .notNeeded)
                XCTAssertEqual(testee.families.targets, [])
            }
        }
    }

    // MARK: - How far an answer goes

    func test_reachText_whenATeacherAnswersTwoFamilies_shouldFollowTheReceivers() {
        environment.app = .teacher
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        let conversation = makeConversationOfTwoFamilies()

        // WHEN
        open(.init(fromType: .replyAll(conversation: conversation), reader: .teacher))
        // THEN
        XCTAssertEqual(testee.reachText, "The answer goes to 2 families, 4 people.")

        // WHEN the teacher takes one pupil out, the guardian still gets it
        testee.recipients.first { $0.ids == ["3"] }.map(testee.didRemoveRecipient.accept)
        // THEN
        XCTAssertEqual(testee.reachText, "The answer goes to 2 families, 3 people.")

        // WHEN
        testee.recipients.first { $0.ids == ["5"] }.map(testee.didRemoveRecipient.accept)
        // THEN
        XCTAssertNil(testee.reachText)
    }

    func test_reachText_whenThePersonIsNoTeacher_shouldCountOnlyTheReceivers() {
        environment.app = .parent
        let conversation = makeConversationOfTwoFamilies()

        // WHEN
        open(.init(fromType: .replyAll(conversation: conversation), reader: .parent))
        // THEN
        XCTAssertEqual(testee.reachText, "The answer goes to 4 people.")

        // WHEN two are left
        for id in ["3", "5"] {
            testee.recipients.first { $0.ids == [id] }.map(testee.didRemoveRecipient.accept)
        }
        // THEN
        XCTAssertNil(testee.reachText)
    }

    func test_reachText_withANewMessage_shouldBeNil() {
        for app in [AppEnvironment.App.teacher, .student, .parent] {
            environment.app = app
            open(.init(fromType: .new))
            testee.selectedRecipients.send(["2", "3", "4"].map { Recipient(id: $0, name: "name", avatarURL: nil) })

            XCTAssertNil(testee.reachText)
        }
    }

    // MARK: - What stops an answer

    func test_answer_toAChildWithoutALogin_shouldNeverGoOut() throws {
        environment.app = .teacher
        familyInteractor.logins = ["2": false]
        Conversation.make(from: .make(
            id: "42",
            participants: [.make(id: "2", common_courses: ["42": ["StudentEnrollment"]])],
            audience: ["2"],
            context_code: "course_42"
        ))

        for state in [MessageDraft.State.draft, .notSent, .waiting, .maybeSent] {
            try openAnswer(to: ["2"], in: state)

            XCTAssertEqual(testee.sendButtonActive, false)
            XCTAssertEqual(testee.stopLine?.notes.first?.isRed, true)
            XCTAssertEqual(testee.stopLine?.notes.first?.text.contains("has no login of their own, so nobody can read an answer here."), true)

            // WHEN the button of an alert presses all the same
            testee.didTapSend.accept(WeakViewController())
            testee.sendAgainButtonDidTap(WeakViewController())
            drainMainQueue()
            // THEN the text is still there
            XCTAssertEqual(interactor.sendCount, 0)
            XCTAssertEqual(testee.isSending, false)
            XCTAssertEqual(testee.bodyText, testData.text)
            XCTAssertEqual(waitingDrafts.first?.content.text, testData.text)
        }
    }

    func test_answer_toSeveralFamilies_shouldGoOutOnlyAfterTheNames() throws {
        environment.app = .teacher
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        _ = makeConversationOfTwoFamilies()

        for state in [MessageDraft.State.draft, .notSent] {
            try openAnswer(to: ["2", "3", "4", "5"], in: state)
            XCTAssertEqual(testee.reachText, "The answer goes to 2 families, 4 people.")

            // WHEN
            testee.didTapSend.accept(WeakViewController())
            // THEN
            XCTAssertEqual(testee.openedNames, .toSend)
            XCTAssertEqual(interactor.sendCount, 0)

            // WHEN the person closes the list
            testee.openedNames = nil
            testee.namesDidClose()
            // THEN
            XCTAssertEqual(interactor.sendCount, 0)

            // WHEN the person presses below the names
            try pressBelowTheNames()
            // THEN it waits until the list has gone
            XCTAssertNil(testee.openedNames)
            XCTAssertEqual(interactor.sendCount, 0)
            testee.namesDidClose()
            XCTAssertEqual(interactor.sendCount, 1)
            XCTAssertEqual(interactor.answeredParameters?.recipientIDs.sorted(), ["2", "3", "4", "5"])

            // WHEN it did not go out, the person knows the names already
            interactor.answer(URLError(.cannotFindHost))
            testee.didTapSend.accept(WeakViewController())
            // THEN
            XCTAssertNil(testee.openedNames)
            XCTAssertEqual(interactor.sendCount, 2)

            // WHEN somebody else is chosen
            interactor.answer(URLError(.cannotFindHost))
            testee.recipients.first { $0.ids == ["5"] }.map(testee.didRemoveRecipient.accept)
            XCTAssertEqual(testee.stopCount, 0)
            testee.didTapSend.accept(WeakViewController())
            // THEN nobody knows if the child of "5" can read it alone, and the page says that first
            XCTAssertNil(testee.openedNames)
            XCTAssertEqual(testee.stopLine?.notes.map(\.isRed), [true])
            XCTAssertEqual(testee.stopCount, 1)

            // WHEN the person has read it
            testee.didTapSend.accept(WeakViewController())
            // THEN
            XCTAssertEqual(testee.openedNames, .toSend)
            XCTAssertEqual(testee.stopCount, 1)
            XCTAssertEqual(interactor.sendCount, 2)
        }
    }

    func test_answer_whenTheListOfNamesIsNotTheOneOfNow_shouldSayThatNothingWasSent() throws {
        environment.app = .teacher
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        _ = makeConversationOfTwoFamilies()
        try openAnswer(to: ["2", "3", "4", "5"], in: .draft)
        testee.didTapSend.accept(WeakViewController())
        let oldLine = TalkLine(of: try XCTUnwrap(testee.stops))

        // WHEN somebody is not in it any more, and the button still has the old names
        testee.recipients.last.map(testee.didRemoveRecipient.accept)
        testee.namesDidSend(oldLine)
        XCTAssertEqual(testee.isShowingErrorDialog, false)
        testee.namesDidClose()

        // THEN
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(testee.bodyText, testData.text)
    }

    func test_answer_whenTheNamesCloseWhileItGoesOut_shouldNotGoOutTwice() throws {
        environment.app = .teacher
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        _ = makeConversationOfTwoFamilies()
        try openAnswer(to: ["2", "3", "4", "5"], in: .draft)
        try pressBelowTheNames()

        // WHEN another press sends it before the list has gone
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(testee.isSending, true)
        testee.namesDidClose()

        // THEN
        XCTAssertEqual(interactor.sendCount, 1)
    }

    func test_answer_whenThePressComesBeforeTheGuardians_shouldWaitForThem() throws {
        environment.app = .teacher
        let guardians = PassthroughSubject<[String: Set<String>], Error>()
        familyInteractor.lateGuardianIDs = guardians
        _ = makeConversationOfTwoFamilies()
        try openAnswer(to: ["2", "3", "4", "5"], in: .draft)

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.isSending, true)
        XCTAssertEqual(interactor.sendCount, 0)

        // WHEN
        guardians.send(["2": ["4"], "3": ["5"]])
        waitUntil(5) { testee.openedNames == .toSend }
        // THEN
        XCTAssertEqual(testee.openedNames, .toSend)
        XCTAssertEqual(testee.isSending, false)
        XCTAssertEqual(interactor.sendCount, 0)
    }

    func test_openedNames_whenTheListDidNotOpen_shouldBeSetAnew() throws {
        environment.app = .teacher
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        _ = makeConversationOfTwoFamilies()
        try openAnswer(to: ["2", "3", "4", "5"], in: .draft)
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(testee.openedNames, .toSend)
        var values: [TalkFieldViewModel.OpenedNames?] = []
        let subscription = testee.$openedNames.dropFirst().sink { values.append($0) }

        // WHEN an alert was in its way
        testee.didTapSend.accept(WeakViewController())

        // THEN
        XCTAssertEqual(values, [nil, .toSend])
        subscription.cancel()
    }

    func test_sendAnyway_afterTheNames_shouldGoOutOnce() throws {
        environment.app = .teacher
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        _ = makeConversationOfTwoFamilies()
        try openAnswer(to: ["2", "3", "4", "5"], in: .waiting)
        interactor.outcomes = [.notSent]

        // WHEN
        try pressBelowTheNames()
        testee.namesDidClose()
        // THEN the server does not have it yet
        waitUntil(5) { testee.isShowingNoAnswerAlert }
        XCTAssertEqual(testee.isShowingNoAnswerAlert, true)
        XCTAssertEqual(interactor.sendCount, 0)

        // WHEN
        testee.sendAnywayButtonDidTap()
        // THEN
        XCTAssertNil(testee.openedNames)
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(interactor.answeredParameters?.recipientIDs.sorted(), ["2", "3", "4", "5"])
    }

    func test_answer_thatCanBeThereAlready_shouldShowTheNamesOfSeveralFamiliesToo() throws {
        environment.app = .teacher
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        _ = makeConversationOfTwoFamilies()

        try openAnswer(to: ["2", "3", "4", "5"], in: .maybeSent)
        testee.sendAgainButtonDidTap(WeakViewController())

        XCTAssertEqual(testee.openedNames, .toSend)
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(interactor.lookCount, 0)
    }

    func test_answer_whenTheGuardiansAreNotKnown_shouldWait() throws {
        environment.app = .teacher
        familyInteractor.guardianIDs = nil
        _ = makeConversationOfTwoFamilies()
        try openAnswer(to: ["2", "3", "4", "5"], in: .draft)

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isShowingErrorDialog }
        // THEN
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.isSending, false)

        // WHEN Canvas answers the next time
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        testee.isShowingErrorDialog = false
        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.openedNames == .toSend }
        // THEN
        XCTAssertEqual(testee.openedNames, .toSend)
        XCTAssertEqual(interactor.sendCount, 0)
    }

    func test_answer_whenTheConversationIsNotKnown_shouldNotGoOut() throws {
        environment.app = .teacher
        api.mock(GetConversation(id: "42"), error: URLError(.notConnectedToInternet))
        try openAnswer(to: ["2", "3"], in: .draft)

        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isShowingErrorDialog }

        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.bodyText, testData.text)
    }

    func test_answer_withSomebodyWhoIsNotInTheTalk_shouldWaitUntilTheyAreTakenOut() throws {
        environment.app = .teacher
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        _ = makeConversationOfTwoFamilies()
        try openAnswer(to: ["2", "4", "9"], in: .draft)
        let text = "name 9 is not in this conversation. Remove name 9, or write a new message."
        XCTAssertEqual(testee.stopLine?.notes, [.init(text: text, isRed: true)])
        XCTAssertEqual(testee.sendButtonActive, false)

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertNil(testee.openedNames)
        XCTAssertEqual(testee.recipients.filter(testee.canRemove).flatMap(\.ids), ["9"])

        // WHEN the person takes them out
        testee.recipients.last.map(testee.didRemoveRecipient.accept)
        // THEN
        XCTAssertEqual(testee.stopLine?.notes, [])
        XCTAssertEqual(testee.bodyText, testData.text)
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(interactor.answeredParameters?.recipientIDs.sorted(), ["2", "4"])
    }

    func test_answer_withSeveralPeopleWhoAreNotInTheTalk_shouldNameThem() throws {
        environment.app = .teacher
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        _ = makeConversationOfTwoFamilies()

        // WHEN nobody else gets it
        try openAnswer(to: ["8", "9"], in: .draft)
        // THEN
        XCTAssertEqual(
            testee.stopLine?.notes.map(\.text),
            ["name 8 and name 9 are not in this conversation. Remove them, or write a new message."]
        )

        // WHEN they are taken out
        testee.recipients.forEach(testee.didRemoveRecipient.accept)
        // THEN the text waits for somebody
        XCTAssertNil(testee.stopLine)
        XCTAssertEqual(testee.sendButtonActive, false)
        XCTAssertEqual(testee.bodyText, testData.text)

        // WHEN only a part of a list is in the talk
        let list = Recipient(ids: ["2", "9"], name: "some list", avatarURL: nil)
        try openAnswer(to: [], in: .draft, recipients: [list])
        // THEN
        XCTAssertEqual(testee.stops?.outsiders, [list])
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(interactor.sendCount, 0)
    }

    func test_answer_whenThePhoneHasTheTalkWithoutItsPeople_shouldLoadItAgain() throws {
        environment.app = .teacher
        familyInteractor.logins = ["2": true]
        let makeTalk = { (audience: [String]) in
            APIConversation.make(
                id: "42",
                participants: [.make(id: "2", common_courses: ["42": ["StudentEnrollment"]])],
                audience: audience,
                context_code: "course_42"
            )
        }
        Conversation.make(from: makeTalk([]))
        api.mock(GetConversation(id: "42"), error: URLError(.notConnectedToInternet))
        try openAnswer(to: ["2"], in: .draft)
        // Nobody is called an outsider
        XCTAssertNil(testee.stopLine)
        XCTAssertEqual(testee.sendButtonActive, true)

        // WHEN there is no answer, or one without the people
        for value in [nil, makeTalk([])] {
            if let value { api.mock(GetConversation(id: "42"), value: value) }
            testee.isShowingErrorDialog = false
            testee.didTapSend.accept(WeakViewController())
            waitUntil(5) { testee.isShowingErrorDialog }
            // THEN
            XCTAssertEqual(testee.isShowingErrorDialog, true)
            XCTAssertEqual(testee.isSending, false)
            XCTAssertNil(testee.stopLine)
            XCTAssertEqual(interactor.sendCount, 0)
        }

        // WHEN the people come
        api.mock(GetConversation(id: "42"), value: makeTalk(["2"]))
        testee.isShowingErrorDialog = false
        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { interactor.sendCount == 1 }
        // THEN
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(interactor.answeredParameters?.recipientIDs, ["2"])
    }

    func test_answer_thatNobodyCanChange_shouldOfferToCopyItAndNotToRemoveSomebody() throws {
        environment.app = .teacher
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        familyInteractor.logins = ["3": false]
        _ = makeConversationOfTwoFamilies()

        for state in [MessageDraft.State.waiting, .maybeSent] {
            // WHEN one is not in the talk
            try openAnswer(to: ["2", "4", "9"], in: state)
            // THEN
            XCTAssertEqual(testee.stopLine?.notes.map(\.text), ["name 9 is not in this conversation. Write a new message."])
            XCTAssertEqual(testee.canOnlyCopy, true)

            // WHEN several are not
            try openAnswer(to: ["2", "4", "8", "9"], in: state)
            // THEN
            XCTAssertEqual(testee.stopLine?.notes.map(\.text), ["name 8 and name 9 are not in this conversation. Write a new message."])

            // WHEN only a child without a login gets it. "2" has written in the talk, so they can read there.
            try openAnswer(to: ["3"], in: state)
            // THEN
            XCTAssertEqual(testee.canOnlyCopy, true)

            // WHEN it can go out
            try openAnswer(to: ["2", "4"], in: state)
            // THEN
            XCTAssertEqual(testee.canOnlyCopy, false)
        }

        // WHEN the person can change it
        try openAnswer(to: ["2", "4", "9"], in: .notSent)
        // THEN
        XCTAssertEqual(testee.stopLine?.notes.map(\.text), ["name 9 is not in this conversation. Remove name 9, or write a new message."])
        XCTAssertEqual(testee.canOnlyCopy, false)
    }

    func test_canAddRecipients_shouldBeTrueOnlyForANewOrForwardedMessage() throws {
        let conversation = makeConversationOfTwoFamilies()

        for type in [ComposeMessageOptions.MessageType.reply(conversation: conversation), .replyAll(conversation: conversation)] {
            open(.init(fromType: type))
            XCTAssertEqual(testee.isCourseVisible, true)
            XCTAssertEqual(testee.canAddRecipients, false)
            XCTAssertEqual(testee.recipients.contains(where: testee.canRemove), false)
        }

        try openAnswer(to: ["2"], in: .draft)
        XCTAssertEqual(testee.canAddRecipients, false)

        for type in [ComposeMessageOptions.MessageType.new, .forward(conversation: conversation, message: nil)] {
            open(.init(fromType: type))
            testee.selectedRecipients.send([testData.recipient])
            XCTAssertEqual(testee.canAddRecipients, true)
            XCTAssertEqual(testee.canRemove(testData.recipient), true)
        }
    }

    func test_answer_toOneFamily_shouldGoOutWithTheFirstPress() throws {
        environment.app = .teacher
        familyInteractor.guardianIDs = ["2": ["4"], "3": ["5"]]
        _ = makeConversationOfTwoFamilies()
        try openAnswer(to: ["2", "4"], in: .draft)

        testee.didTapSend.accept(WeakViewController())

        XCTAssertNil(testee.openedNames)
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(interactor.answeredParameters?.recipientIDs.sorted(), ["2", "4"])
    }

    func test_newMessage_shouldHaveNoneOfTheStopsOfAnAnswer() {
        environment.app = .teacher
        familyInteractor.logins = ["2": false]
        let conversation = makeConversationOfTwoFamilies()

        for type in [ComposeMessageOptions.MessageType.new, .forward(conversation: conversation, message: nil)] {
            open(.init(fromType: type))

            XCTAssertNil(testee.stops)
            XCTAssertNil(testee.stopLine)
        }
    }

    private func pressBelowTheNames() throws {
        testee.didTapSend.accept(WeakViewController())
        let stops = try XCTUnwrap(testee.stops)
        let line = TalkLine(of: stops)
        stops.didOpenNames(line, in: "some list")
        testee.namesDidSend(line)
        stops.didCloseNames(in: "some list")
    }

    /// The page of a letter, as the list of messages and "Retry" in a talk open it.
    private func openAnswer(to receiverIDs: [String], in state: MessageDraft.State, recipients: [Recipient]? = nil) throws {
        testee = nil
        store.drafts(of: currentSession).forEach { store.remove($0.id, of: currentSession) }
        let recipients = recipients ?? receiverIDs.map { Recipient(id: $0, name: "name \($0)", avatarURL: nil) }
        var draft = MessageDraft.make(
            id: UUID.string,
            session: currentSession,
            kind: .replyAll,
            conversationID: "42",
            content: .init(recipients: recipients, subject: testData.subject, text: testData.text)
        )
        draft.isSendFailed = state != .draft
        if [.waiting, .maybeSent].contains(state) {
            let sentAt = Clock.now.addingTimeInterval(state == .waiting ? -60 : -2 * MessageDraft.waitingTime)
            let parameters = MessageParameters(
                subject: testData.subject, body: testData.text, recipientIDs: receiverIDs, attachmentIDs: [], context: nil, conversationID: "42",
                bulkMessage: false, includedMessages: nil
            )
            draft.attempts = [SendAttempt(parameters: parameters, isAnswer: true, startedAt: sentAt)]
            draft.lastSentAt = sentAt
            draft.sentContent = draft.content
        }
        XCTAssertEqual(draft.state, state)
        try store.save(draft, of: currentSession)
        open(.init(draft: draft))
    }

    private func makeConversationOfTwoFamilies() -> Conversation {
        .make(from: .make(
            id: "42",
            participants: [
                .make(id: "2", common_courses: ["42": ["StudentEnrollment"]]),
                .make(id: "3", common_courses: ["42": ["StudentEnrollment"]]),
                .make(id: "4", common_courses: ["42": ["ObserverEnrollment"]]),
                .make(id: "5", common_courses: ["42": ["ObserverEnrollment"]])
            ],
            audience: ["2", "3", "4", "5"],
            context_code: "course_42",
            messages: [.make(author_id: "2", participating_user_ids: ["1", "2", "3", "4", "5"])]
        ))
    }

    func test_severalFamilies_shouldGetSeparateMessagesAndTheDraftKnowsWhoHasGotIt() {
        openPageOfTeacherWithTwoFamilies()

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["1", "4"])
        XCTAssertEqual(testee.sendProgress?.number, 1)
        XCTAssertEqual(testee.sendProgress?.count, 2)

        // WHEN the first one has arrived
        interactor.answer(nil)
        // THEN
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["2", "5"])
        XCTAssertEqual(testee.sendProgress?.number, 2)
        XCTAssertEqual(waitingDrafts.first?.deliveries?.map(\.state), [.sent, .open])

        // WHEN the server refuses the second one
        interactor.answer(NSError.instructureError("some error", code: HttpError.badRequest))
        // THEN
        XCTAssertEqual(testee.isShowingNotAllAlert, true)
        XCTAssertEqual(testee.notAllText, "It was not possible to send it to name 2.")
        XCTAssertEqual(testee.partlySentText, "Sent to 1 of 2")
        XCTAssertEqual(testee.isReadOnly, true)
        XCTAssertEqual(waitingDrafts.first?.state, .notSent)

        // WHEN the teacher closes the app and opens the draft
        openWaitingDraft()
        testee.didTapSend.accept(WeakViewController())
        // THEN only the second family gets it
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["2", "5"])
        interactor.answer(nil)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    func test_severalFamilies_shouldNeverBeSplit() {
        openPageOfTeacherWithTwoFamilies()
        // For example from the list of hand-ins
        testee.sendIndividual = true

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(interactor.parameters?.recipientIDs, ["1", "4"])
        XCTAssertEqual(interactor.parameters?.bulkMessage, false)
    }

    func test_severalFamilies_whenOneCanHaveItAlready_shouldAskFirst() {
        openPageOfTeacherWithTwoFamilies()
        let both = familyInteractor.receivers
        familyInteractor.receivers = both.map { FamilyReceivers(families: Array($0.families.prefix(1)), teachers: [], others: []) }
        testee.families.retry()
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        XCTAssertEqual(interactor.sendCount, 1)

        // WHEN the teacher adds a pupil
        familyInteractor.receivers = both
        testee.families.retry()
        interactor.outcomes = [.sent]
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(testee.isShowingSendAgainDialog, true)
        XCTAssertEqual(interactor.sendCount, 1)

        // WHEN the teacher wants it
        testee.sendAgainAlert.notifyCompletion(isConfirmed: true)
        // THEN
        XCTAssertEqual(interactor.sendCount, 2)
        XCTAssertEqual(testee.deliveries?.count, 2)
    }

    func test_severalFamilies_whenNobodyHasGotItAfterAnOlderTry_shouldNotTakeTheOlderOneForThisMessage() {
        openPageOfTeacherWithTwoFamilies()
        let both = familyInteractor.receivers
        familyInteractor.receivers = both.map { FamilyReceivers(families: Array($0.families.prefix(1)), teachers: [], others: []) }
        testee.families.retry()
        sendWithoutAnAnswer()

        // WHEN the teacher adds a pupil, and there is no network
        familyInteractor.receivers = both
        testee.didSelectRecipient.accept(Recipient(id: "2", name: "name 2", avatarURL: nil))
        sendAgainWithoutANetwork()

        // THEN
        XCTAssertEqual(waitingDrafts.map(\.state), [.notSent])
        assertDraftStaysWhenTheOlderOneHasArrived()
        assertDraftGoesTo([["1", "4"], ["2", "5"]])
    }

    func test_severalFamilies_whenOnlyOneHasGotItAfterAnOlderTry_shouldKeepTheDraftForTheOther() {
        openPageOfTeacherWithTwoFamilies()
        let both = familyInteractor.receivers
        familyInteractor.receivers = both.map { FamilyReceivers(families: Array($0.families.prefix(1)), teachers: [], others: []) }
        testee.families.retry()
        sendWithoutAnAnswer()

        // WHEN
        familyInteractor.receivers = both
        testee.families.retry()
        testee.didTapSend.accept(WeakViewController())
        testee.sendAgainAlert.notifyCompletion(isConfirmed: true)
        interactor.answer(nil)
        interactor.answer(NSError.instructureError("some error", code: HttpError.badRequest))
        leaveTheApp()
        testee = nil

        // THEN
        XCTAssertEqual(waitingDrafts.map(\.state), [.notSent])
        assertDraftStaysWhenTheOlderOneHasArrived()
        openWaitingDraft()
        XCTAssertEqual(testee.partlySentText, "Sent to 1 of 2")
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["2", "5"])
    }

    func test_group_whenAPupilHasJoinedAfterAnOlderTry_shouldNotTakeTheOlderOneForThisMessage() {
        openPageOfTeacherWithAGroup(of: ["2"])
        sendWithoutAnAnswer()

        // WHEN the group is the same receiver, but has one more family
        familyInteractor.receivers = makeReceivers(ofGroupWith: ["2", "3"])
        testee.families.retry()
        sendAgainWithoutANetwork()

        // THEN
        XCTAssertEqual(waitingDrafts.map(\.state), [.notSent])
        assertDraftStaysWhenTheOlderOneHasArrived()
        assertDraftGoesTo([["2"], ["3"]])
    }

    private func sendWithoutAnAnswer() {
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        XCTAssertEqual(interactor.sendCount, 1)
    }

    private func sendAgainWithoutANetwork() {
        testee.didTapSend.accept(WeakViewController())
        testee.sendAgainAlert.notifyCompletion(isConfirmed: true)
        interactor.answer(URLError(.cannotFindHost))
        XCTAssertNil(testee.deliveries)
        XCTAssertEqual(testee.isShowingNotAllAlert, true)
        leaveTheApp()
        // The page has closed
        testee = nil
    }

    private func assertDraftStaysWhenTheOlderOneHasArrived() {
        let watcher = MessageDraftWatcher(store: store, processManager: processManager) { _, _, attempts in
            Just(attempts.map { _ in .sent }).setFailureType(to: Error.self).eraseToAnyPublisher()
        }
        watcher.start(env: environment)
        drainMainQueue()
        XCTAssertEqual(waitingDrafts.count, 1)
    }

    private func assertDraftGoesTo(_ receiverIDs: [[String]]) {
        openWaitingDraft()
        XCTAssertEqual(testee.isReadOnly, false)
        testee.didTapSend.accept(WeakViewController())
        testee.sendAgainAlert.notifyCompletion(isConfirmed: true)
        for ids in receiverIDs {
            XCTAssertEqual(interactor.parameters?.recipientIDs.sorted(), ids)
            interactor.answer(nil)
        }
        XCTAssertEqual(interactor.sendCount, receiverIDs.count)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    func test_group_shouldBeReadAgainBeforeTheMessageGoesOut() {
        openPageOfTeacherWithAGroup(of: ["2", "3"])

        // WHEN the pupil 2 leaves the group before the teacher sends
        familyInteractor.receivers = makeReceivers(ofGroupWith: ["3"])
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["3"])
        interactor.answer(nil)
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    func test_group_whileItIsReadBeforeTheSend_shouldChangeOnlyTheTitle() {
        openPageOfTeacherWithAGroup(of: ["2", "3", "4"], unreached: ["4"])
        let group = testee.recipients[0]
        let before = (testee.families.state, testee.families.hasStatus, testee.families.unreachableText, testee.pillDetail(for: group))

        // WHEN the server needs some time
        familyInteractor.isSlow = true
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(testee.barTitle, "Sending…")
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.families.state, before.0)
        XCTAssertEqual(testee.families.hasStatus, before.1)
        XCTAssertEqual(testee.families.unreachableText, before.2)
        XCTAssertEqual(testee.pillDetail(for: group), before.3)

        // WHEN the teacher wants to see the names now
        testee.openList(of: group)
        // THEN
        XCTAssertNil(testee.openedList)
    }

    func test_group_whenItCannotBeReadAgain_shouldSendNothingAndKeepTheText() {
        openPageOfTeacherWithAGroup(of: ["2", "3"])

        // WHEN
        familyInteractor.receivers = nil
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(testee.families.state, .failed)
        XCTAssertEqual(testee.bodyText, testData.text)

        // WHEN the server answers again
        familyInteractor.receivers = makeReceivers(ofGroupWith: ["2", "3"])
        testee.families.retry()
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["2"])
    }

    func test_group_whenAPupilWhoCannotBeReachedHasJoined_shouldStopOnce() {
        openPageOfTeacherWithAGroup(of: ["2"])
        familyInteractor.receivers = makeReceivers(ofGroupWith: ["2"])
        familyInteractor.receivers?.families.append(PupilFamily(pupil: .init(id: "3", name: "name 3", avatarURL: nil), guardians: [], hasLogin: false))

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.isSending, false)
        XCTAssertEqual(testee.isShowingErrorDialog, false)
        XCTAssertEqual(testee.families.unreachableText, "There is no guardian for name 3. The message is not sent to the student.")

        // WHEN the teacher has seen it
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["2"])
    }

    // MARK: - No other teacher

    func test_send_whenThereIsNoOtherTeacher_shouldSayItAndSendNothing() {
        write()
        let allTeachers = Recipient(ids: [], name: "All Teachers", avatarURL: nil)
        testee.selectedRecipients.send([allTeachers])
        XCTAssertEqual(testee.sendButtonActive, true)
        XCTAssertNil(testee.nobodyText)

        // WHEN
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.isSending, false)
        XCTAssertEqual(testee.nobodyText, "The message was not sent. There are no other teachers in the course.")
        XCTAssertEqual(testee.bodyText, testData.text)

        // WHEN somebody else gets it too
        testee.selectedRecipients.send([allTeachers, testData.recipient])
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertNil(testee.nobodyText)
        XCTAssertEqual(interactor.parameters?.recipientIDs, testData.recipient.ids)
    }

    func test_pillDetail_whenThereIsNoOtherTeacher_shouldNotSpeakOfStudents() {
        openPageOfTeacherWithTwoFamilies()
        let allTeachers = Recipient(ids: [], name: "All Teachers", avatarURL: nil)

        testee.selectedRecipients.send([allTeachers, testData.recipient])

        XCTAssertEqual(testee.families.state, .ready)
        XCTAssertNil(testee.pillDetail(for: allTeachers))
        XCTAssertEqual(testee.families.pillText(for: allTeachers), "All Teachers")
    }

    func test_send_whenThePersonChoosesTheirOwnName_shouldSendIt() {
        write()
        testee.selectedRecipients.send([Recipient(id: currentSession.userID, name: "own name", avatarURL: nil)])

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(interactor.parameters?.recipientIDs, [currentSession.userID])
    }

    // MARK: - Who gets it

    func test_openList_shouldReadTheGroupAgain() {
        openPageOfTeacherWithAGroup(of: ["2", "3"])
        let group = testee.recipients[0]
        XCTAssertEqual(testee.pillDetail(for: group), "2 students")

        // WHEN a pupil has left the group
        familyInteractor.receivers = makeReceivers(ofGroupWith: ["3"])
        testee.openList(of: group)
        // THEN
        XCTAssertEqual(testee.openedList?.title, "group 7")
        XCTAssertEqual(testee.list(of: group)?.pupils.map(\.id), ["3"])
        XCTAssertEqual(testee.pillDetail(for: group), "1 student")

        // WHEN the teacher sends
        testee.didTapSend.accept(WeakViewController())
        // THEN it goes to those on the page
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["3"])
    }

    func test_pillDetail_whenTheGuardiansAreNotKnown_shouldKeepThePlace() {
        openPageOfTeacherWithAGroup(of: ["2"])

        familyInteractor.receivers = nil
        testee.families.retry()

        XCTAssertEqual(testee.pillDetail(for: testee.recipients[0]), "")
        XCTAssertNil(testee.pillDetail(for: testData.recipient))
    }

    func test_list_whenAPartIsSent_shouldHaveThoseOfTheFirstPress() {
        openPageOfTeacherWithAGroup(of: ["2", "3"])
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(nil)
        interactor.answer(NSError.instructureError("some error", code: HttpError.badRequest))

        // WHEN the group has changed, and the teacher opens the draft
        familyInteractor.receivers = makeReceivers(ofGroupWith: ["4"])
        openWaitingDraft()
        testee.openList(of: testee.recipients[0])
        // THEN
        XCTAssertEqual(testee.list(of: testee.recipients[0])?.pupils.map(\.name), ["name 2", "name 3"])
        XCTAssertEqual(testee.pillDetail(for: testee.recipients[0]), "2 students")
    }

    func test_list_whenTheMessageToOneFamilyCanBeThere_shouldHaveThoseOfTheFirstPress() {
        addTeardownBlock { Clock.reset() }
        openPageOfTeacherWithAGroup(of: ["2"])
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        leaveTheApp()

        familyInteractor.receivers = makeReceivers(ofGroupWith: ["3", "4"])
        Clock.mockNow(Date().addingTimeInterval(700))
        openWaitingDraft()

        XCTAssertEqual(testee.isMaybeSent, true)
        XCTAssertEqual(testee.list(of: testee.recipients[0])?.pupils.map(\.id), ["2"])
    }

    func test_list_whenThePupilWasChosenAloneBefore_shouldHaveThemInTheGroupToo() {
        addTeardownBlock { Clock.reset() }
        openPageOfTeacherWithAGroup(of: ["2"])
        let group = testee.recipients[0]
        familyInteractor.receivers?.pupilIDsByGroup = [:]
        testee.selectedRecipients.send([Recipient(id: "2", name: "name 2", avatarURL: nil)])
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        Clock.mockNow(Date().addingTimeInterval(601))

        // WHEN the same message goes to a group with only this pupil
        familyInteractor.receivers = makeReceivers(ofGroupWith: ["2"])
        testee.selectedRecipients.send([group])
        interactor.outcomes = [.notSent]
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        leaveTheApp()
        Clock.mockNow(Date().addingTimeInterval(1300))
        openWaitingDraft()

        // THEN
        XCTAssertEqual(testee.isMaybeSent, true)
        XCTAssertEqual(testee.pillDetail(for: group), "1 student")
    }

    func test_unreachedDidTap_whenANameIsMissing_shouldNotOpenAnEmptyPage() {
        openPageOfTeacherWithAGroup(of: ["2", "3", "4"], unreached: ["2", "3", "4"])

        familyInteractor.receivers?.others = [Recipient(ids: ["7", "8"], name: "everybody", avatarURL: nil)]
        testee.families.retry()
        testee.unreachedDidTap()

        // The group has its own list, but nobody knows all receivers
        XCTAssertEqual(testee.families.hasManyUnreached, false)
        XCTAssertEqual(testee.families.unreachableText?.contains("name 2"), true)
        XCTAssertNil(testee.list(of: nil))
    }

    func test_unreachedDidTap_shouldOpenTheListThatHasAllOfThem() {
        openPageOfTeacherWithAGroup(of: ["2", "3", "4", "5"], unreached: ["3", "4", "5"])

        // WHEN they are all in the group
        testee.unreachedDidTap()
        // THEN
        XCTAssertEqual(testee.openedList?.recipient?.groupID, "7")

        // WHEN one is chosen alone
        familyInteractor.receivers?.pupilIDsByGroup = ["7": ["2", "3", "4"]]
        testee.families.retry()
        testee.unreachedDidTap()
        // THEN
        XCTAssertNil(testee.openedList?.recipient)
        XCTAssertEqual(testee.openedList?.title, "Recipients")
        XCTAssertEqual(testee.list(of: nil)?.unreached.count, 3)
    }

    func test_group_whenAllPupilsHaveLeftIt_shouldSendNothing() {
        openPageOfTeacherWithAGroup(of: ["2", "3"])

        familyInteractor.receivers = makeReceivers(ofGroupWith: [])
        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.isSending, false)
        XCTAssertEqual(testee.isShowingErrorDialog, false)
        XCTAssertEqual(testee.families.emptyGroupText, "The message was not sent. There are no students in the group right now.")
        XCTAssertEqual(testee.bodyText, testData.text)

        // WHEN a pupil is in it again
        familyInteractor.receivers = makeReceivers(ofGroupWith: ["2"])
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(interactor.sendCount, 0)
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertNil(testee.families.emptyGroupText)
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["2"])
    }

    func test_group_whenAnEarlierTryCanHaveArrived_shouldNotSayThatNothingWasSent() {
        openPageOfTeacherWithAGroup(of: ["2"])
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        XCTAssertEqual(interactor.sendCount, 1)

        familyInteractor.receivers = makeReceivers(ofGroupWith: [])
        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(testee.families.emptyGroupText, "There are no students in the group right now.")
    }

    func test_group_whenTheMessageCanBeThere_shouldGoOnWithThoseOfTheFirstPress() {
        addTeardownBlock { Clock.reset() }
        openPageOfTeacherWithAGroup(of: ["2"])
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.timedOut))
        leaveTheApp()

        // WHEN the group is empty, has other pupils, or is deleted
        let groups = [makeReceivers(ofGroupWith: []), makeReceivers(ofGroupWith: ["3", "4"]), nil]
        for (index, receivers) in groups.enumerated() {
            familyInteractor.receivers = receivers
            Clock.mockNow(Date().addingTimeInterval(700 * Double(index + 1)))
            openWaitingDraft()
            XCTAssertEqual(testee.isMaybeSent, true)
            interactor.outcomes = [.notSent]
            testee.sendAgainButtonDidTap(WeakViewController())
            // THEN
            XCTAssertEqual(interactor.sendCount, 1)
            XCTAssertEqual(interactor.parameters?.recipientIDs, ["2"])
        }
    }

    func test_group_whenAllPupilsHaveLeftItAndAnotherPupilIsChosen_shouldGoToTheOther() {
        openPageOfTeacherWithAGroup(of: ["2", "3"])

        familyInteractor.receivers = FamilyReceivers(
            families: [PupilFamily(pupil: .init(id: "4", name: "name 4", avatarURL: nil), guardians: [], hasLogin: true)],
            teachers: [],
            others: [],
            pupilIDsByGroup: ["7": []]
        )
        testee.families.retry()
        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(interactor.parameters?.recipientIDs, ["4"])
        XCTAssertNil(testee.families.emptyGroupText)
    }

    func test_group_whenTheTeacherOpensTheDraftAgain_shouldStayAGroup() {
        openPageOfTeacherWithAGroup(of: ["2", "3"])
        leaveTheApp()

        openWaitingDraft()

        XCTAssertEqual(testee.recipients.map(\.groupID), ["7"])
        XCTAssertEqual(testee.families.hasGroups, true)
    }

    func test_search_shouldFindAGroupOnlyWhereTheTeacherCanChooseOne() {
        environment.app = .teacher
        groupInteractor.groups = [Recipient(groupID: "7", name: "group 7", pupilIDs: ["2"])]
        let contents = DefaultMessageFieldContents(selectedContext: .init(name: "some name", context: .course("42")))

        // WHEN
        open(.init(fieldsContents: contents))
        testee.textRecipientSearch = "GROUP"
        // THEN
        XCTAssertEqual(testee.searchedRecipients.map(\.groupID), ["7"])

        // WHEN the teacher has chosen it and searches again
        testee.textRecipientSearch = ""
        testee.didSelectRecipient.accept(groupInteractor.groups[0])
        testee.textRecipientSearch = "group"
        // THEN
        XCTAssertEqual(testee.recipients.map(\.groupID), ["7"])
        XCTAssertEqual(testee.searchedRecipients, [])

        // WHEN the person is a pupil
        environment.app = .student
        groupInteractor.askCount = 0
        open(.init(fieldsContents: contents))
        testee.textRecipientSearch = "group"
        // THEN
        XCTAssertEqual(groupInteractor.askCount, 0)
        XCTAssertEqual(testee.searchedRecipients.contains { $0.groupID != nil }, false)
    }

    func test_send_whenTheGuardiansAreMissing_shouldNotGoOutThroughAnOlderQuestion() {
        openPageOfTeacherWithTwoFamilies()
        familyInteractor.receivers = nil
        testee.families.retry()

        testee.didTapSend.accept(WeakViewController())

        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.isShowingErrorDialog, true)
    }

    func test_severalFamilies_whenNobodyHasGotIt_shouldLetTheTeacherChangeTheMessage() {
        openPageOfTeacherWithTwoFamilies()

        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.cannotFindHost))

        XCTAssertEqual(testee.isShowingNotAllAlert, true)
        XCTAssertEqual(testee.isReadOnly, false)
        XCTAssertNil(testee.deliveries)
        XCTAssertEqual(waitingDrafts.first?.state, .notSent)
    }

    func test_severalFamilies_whenThePageHasClosed_shouldGoOnAndComeBackToThePage() {
        openPageOfTeacherWithTwoFamilies(timeUntilSlow: 0)
        let firstInteractor = interactor
        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isSendSlow }
        // The title counts, and that says more
        XCTAssertEqual(testee.barTitle, "Sending 1 of 2…")
        XCTAssertEqual(testee.barSubtitle, nil)

        // WHEN
        testee.didTapCancel.accept(WeakViewController())
        // THEN
        let id = waitingDrafts.first?.id ?? ""
        XCTAssertEqual(sendCenter.isRunning(id), true)
        firstInteractor?.answer(nil)
        XCTAssertEqual(firstInteractor?.parameters?.recipientIDs, ["2", "5"])
        XCTAssertEqual(store.drafts(of: currentSession).first?.deliveries?.map(\.state), [.sent, .open])

        // WHEN the teacher opens it
        openWaitingDraft()
        testee.pageDidAppear(WeakViewController())
        // THEN the page goes on with it, and nothing goes out a second time
        XCTAssertEqual(sendCenter.isRunning(id), false)
        XCTAssertEqual(testee.isSending, true)
        XCTAssertEqual(testee.sendProgress?.number, 2)
        XCTAssertEqual(interactor.sendCount, 0)
        firstInteractor?.answer(nil)
        XCTAssertEqual(testee.isSending, false)
        XCTAssertEqual(waitingDrafts.count, 0)
        // Until the page is gone, it neither says that some have it nor offers to send it again
        XCTAssertEqual(testee.looksSending, true)
        XCTAssertEqual(testee.barTitle, "Sending 2 of 2…")
        XCTAssertEqual(testee.partlySentText, nil)
        testee.didTapCancel.accept(WeakViewController())
        XCTAssertEqual(testee.isShowingCancelDialog, false)
    }

    func test_severalFamilies_whenThePageHasClosedAndNobodyHasGotIt_shouldGoToTheNewReceivers() {
        openPageOfTeacherWithTwoFamilies(timeUntilSlow: 0)
        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isSendSlow }
        testee.didTapCancel.accept(WeakViewController())
        interactor.answer(NSError.instructureError("some error", code: HttpError.badRequest))
        interactor.answer(NSError.instructureError("some error", code: HttpError.badRequest))
        XCTAssertEqual(store.drafts(of: currentSession).first?.state, .notSent)

        // WHEN the teacher opens it and chooses somebody else
        openWaitingDraft()
        XCTAssertNil(testee.deliveries)
        familyInteractor.receivers = FamilyReceivers(
            families: [PupilFamily(pupil: .init(id: "3", name: "name 3", avatarURL: nil), guardians: [], hasLogin: true)],
            teachers: [],
            others: []
        )
        testee.families.retry()
        testee.didTapSend.accept(WeakViewController())

        // THEN
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(interactor.parameters?.recipientIDs, ["3"])
    }

    func test_severalFamilies_whenTheOpenedPageGetsTheLastAnswer_shouldClose() {
        for isAnswerFirst in [true, false] {
            openPageOfTeacherWithTwoFamilies(timeUntilSlow: 0)
            let firstInteractor = interactor
            testee.didTapSend.accept(WeakViewController())
            waitUntil(5) { testee.isSendSlow }
            testee.didTapCancel.accept(WeakViewController())
            firstInteractor?.answer(nil)
            openWaitingDraft()
            let page = UIViewController()

            if isAnswerFirst { firstInteractor?.answer(nil) }
            testee.pageDidAppear(WeakViewController(page))
            if !isAnswerFirst { firstInteractor?.answer(nil) }

            XCTAssertEqual(router.dismissed, page)
            XCTAssertEqual(waitingDrafts.count, 0)
        }
    }

    func test_severalFamilies_whenThePageHasClosed_shouldTakeTheDraftAwayAtTheEnd() {
        openPageOfTeacherWithTwoFamilies(timeUntilSlow: 0)
        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isSendSlow }
        testee.didTapCancel.accept(WeakViewController())

        interactor.answer(nil)
        interactor.answer(nil)

        XCTAssertEqual(interactor.sendCount, 2)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    func test_severalFamilies_whenTheDraftIsDeleted_shouldStop() {
        openPageOfTeacherWithTwoFamilies(timeUntilSlow: 0)
        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isSendSlow }
        testee.didTapCancel.accept(WeakViewController())

        // WHEN for example the person has logged out
        let id = waitingDrafts.first?.id ?? ""
        store.remove(id, of: currentSession)
        interactor.answer(nil)

        // THEN
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(waitingDrafts.count, 0)
        XCTAssertEqual(sendCenter.isRunning(id), false)
    }

    private func openPageOfTeacherWithAGroup(of pupilIDs: [String], unreached: [String] = []) {
        environment.app = .teacher
        familyInteractor.receivers = makeReceivers(ofGroupWith: pupilIDs, unreached: unreached)
        open(.init(fieldsContents: .init(selectedContext: .init(name: "some name", context: .course("42")))))
        write()
        testee.selectedRecipients.send([Recipient(groupID: "7", name: "group 7", pupilIDs: pupilIDs)])
    }

    private func makeReceivers(ofGroupWith pupilIDs: [String], unreached: [String] = []) -> FamilyReceivers {
        FamilyReceivers(
            families: pupilIDs.map { PupilFamily(pupil: .init(id: $0, name: "name \($0)", avatarURL: nil), guardians: [], hasLogin: !unreached.contains($0)) },
            teachers: [],
            others: [],
            pupilIDsByGroup: ["7": pupilIDs]
        )
    }

    private func openPageOfTeacherWithTwoFamilies(timeUntilSlow: TimeInterval = 10) {
        environment.app = .teacher
        let pupil2 = Recipient(id: "2", name: "name 2", avatarURL: nil)
        familyInteractor.receivers = FamilyReceivers(
            families: [
                PupilFamily(pupil: testData.recipient, guardians: [.init(id: "4", name: "guardian 4", avatarURL: nil)], hasLogin: false),
                PupilFamily(pupil: pupil2, guardians: [.init(id: "5", name: "guardian 5", avatarURL: nil)], hasLogin: false)
            ],
            teachers: [],
            others: []
        )
        open(.init(fieldsContents: .init(selectedContext: .init(name: "some name", context: .course("42")))), timeUntilSlow: timeUntilSlow)
        write()
    }

    // MARK: - Full phone

    func test_saveDraft_whenItCannotBeSaved_shouldKeepThePageOpenAndLetThePersonSend() throws {
        try fillThePhone()
        write()

        // WHEN
        testee.didTapCancel.accept(WeakViewController())
        testee.saveDraftButtonDidTap(WeakViewController())
        // THEN
        XCTAssertEqual(testee.isShowingNotSavedAlert, true)
        XCTAssertEqual(interactor.isReleased, false)
        XCTAssertEqual(testee.bodyText, testData.text)
        XCTAssertEqual(testee.sendButtonActive, true)
        XCTAssertEqual(testee.canCloseAtOnce, false)

        // WHEN the person sends it, and no answer comes
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(interactor.sendCount, 1)
        interactor.answer(URLError(.timedOut))
        // THEN the page knows of the attempt, also without a draft
        XCTAssertEqual(testee.isShowingNoAnswerAlert, true)
        XCTAssertEqual(interactor.lookCount, 1)

        // WHEN the person wants to wait, but nothing can be saved
        testee.waitButtonDidTap(WeakViewController())
        // THEN the page must stay
        XCTAssertEqual(interactor.isReleased, false)
        XCTAssertEqual(testee.isShowingNotSavedAlert, true)
        XCTAssertEqual(testee.bodyText, testData.text)
        interactor.outcomes = [.sent]
        testee.didTapSend.accept(WeakViewController())
        XCTAssertEqual(interactor.lookCount, 2)
        XCTAssertEqual(interactor.sendCount, 1)
    }

    func test_saveDraft_whenAnotherAccountIsTheCurrentOne_shouldKeepThePageOpen() {
        write()
        environment.currentSession = .make(userID: "some other id")

        testee.saveDraftButtonDidTap(WeakViewController())

        XCTAssertEqual(testee.isShowingNotSavedAlert, true)
        XCTAssertEqual(interactor.isReleased, false)
        XCTAssertEqual(testee.bodyText, testData.text)
    }

    // MARK: - Nightly download

    func test_nightlyDownload_shouldSaveTheDraftOfThePersonAndSendNothing() {
        environment.userDidLogin(session: currentSession)
        open(.init(fromType: .new))
        write()

        // WHEN the download has another account open
        environment.userDidLogin(session: .make(userID: "some other id"), isSilent: true)
        leaveTheApp()
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(store.drafts(of: currentSession).count + waitingDrafts.count, 1)
        XCTAssertEqual(waitingDrafts.first?.owner.userID, currentSession.userID)
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.isShowingErrorDialog, true)
        XCTAssertEqual(testee.errorAlert.message, "This is not possible right now. Try again in a while.")
        XCTAssertEqual(testee.bodyText, testData.text)

        // WHEN it has come to its end
        environment.userDidLogin(session: currentSession)
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.sendCount, 1)
    }

    func test_nightlyDownload_whenThePageOpensThen_shouldBeThePageOfThePersonOnTheScreen() {
        environment.userDidLogin(session: currentSession)
        environment.userDidLogin(session: .make(userID: "some other id"), isSilent: true)
        settings.signature.send((true, "some signature of the other account"))

        open(.init(fromType: .new))
        drainMainQueue()
        write()
        leaveTheApp()

        XCTAssertEqual(waitingDrafts.first?.owner.userID, currentSession.userID)
        XCTAssertEqual(testee.bodyText, testData.text)
    }

    func test_closeWithoutSaving_shouldBePossibleWhenTheSendHasEnded() throws {
        for error in [URLError(.timedOut) as Error, NSError.instructureError("some error", code: HttpError.badRequest)] {
            try fillThePhone()
            write()

            // WHEN the message is on its way
            testee.didTapSend.accept(WeakViewController())
            waitUntil(5) { testee.isSendSlow }
            testee.didTapCancel.accept(WeakViewController())
            // THEN the page stays
            XCTAssertEqual(testee.isShowingSaveErrorAlert, true)
            XCTAssertEqual(testee.isShowingNotSavedAlert, false)

            // WHEN there is no answer, or a refusal
            interactor.answer(error)
            testee.didTapCancel.accept(WeakViewController())
            XCTAssertEqual(testee.isShowingCancelDialog, true)
            testee.saveDraftButtonDidTap(WeakViewController())
            // THEN the person can leave
            XCTAssertEqual(testee.isShowingNotSavedAlert, true)
            XCTAssertEqual(interactor.isReleased, false)
            testee.closeWithoutSavingButtonDidTap(WeakViewController())
            XCTAssertEqual(interactor.isReleased, true)
        }
    }

    // MARK: - Open

    func test_openedDraft_shouldHaveAllThatWasWritten() {
        settings.signature.send((true, "some signature"))
        open(.init(fromType: .new))
        waitUntil(5) { !testee.bodyText.isEmpty }
        write()
        let text = testee.bodyText
        testee.sendIndividual = true
        leaveTheApp()

        openWaitingDraft()

        // The signature comes only once
        XCTAssertEqual(testee.bodyText, text)
        XCTAssertEqual(text.hasSuffix("some signature"), true)
        XCTAssertEqual(testee.subject, testData.subject)
        XCTAssertEqual(testee.recipients, [testData.recipient])
        XCTAssertEqual(testee.sendIndividual, true)
    }

    func test_openedDraft_ofAnAnswer_shouldAnswerTheSameConversation() {
        let conversation = Conversation.make(from: .make(id: "42", messages: [.make(id: "7")]))
        let options = ComposeMessageOptions(fromType: .reply(conversation: conversation, message: nil))
        open(options)
        testee.bodyText = testData.text
        leaveTheApp()
        testee = nil

        // WHEN the person answers the same message again
        let draft = store.draft(for: options, of: currentSession)
        // THEN
        XCTAssertNotNil(draft)
        XCTAssertNil(store.draft(for: .init(fromType: .replyAll(conversation: conversation, message: nil)), of: currentSession))
        XCTAssertNil(store.draft(for: .init(fromType: .new), of: currentSession))

        // WHEN
        openWaitingDraft()
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.answeredParameters?.conversationID, "42")
        XCTAssertEqual(interactor.answeredParameters?.includedMessages, ["7"])
    }

    // MARK: - Files

    func test_openedDraft_shouldKeepTheCopiesUntilTheFilesAreBack() throws {
        let file = try makeFile()
        write()
        interactor.attachments.send([file])
        leaveTheApp()
        let copy = try XCTUnwrap(waitingDrafts.first?.attachments.first?.copy)

        // WHEN the page saves before the files are in the list
        openWaitingDraft()
        testee.bodyText = "other text"
        leaveTheApp()
        // THEN
        XCTAssertEqual(interactor.restored.map(\.name), ["some name.txt"])
        XCTAssertEqual(waitingDrafts.first?.content.text, "other text")
        XCTAssertEqual(waitingDrafts.first?.attachments.first?.copy, copy)

        // WHEN they are, and the upload has come to its end
        file.id = "some id"
        interactor.attachments.send([file])
        leaveTheApp()
        // THEN
        XCTAssertEqual(waitingDrafts.first?.attachments.first?.id, "some id")
        // The server can still leave it out of the message
        XCTAssertNotNil(waitingDrafts.first?.attachments.first?.copy)

        // WHEN the person takes the file away
        interactor.attachments.send([])
        leaveTheApp()
        // THEN
        XCTAssertEqual(waitingDrafts.first?.attachments.count, 0)
    }

    func test_openedDraft_whenItsFileIsDeletedInCanvas_shouldReplaceIt() throws {
        let file = try makeFile()
        write()
        interactor.attachments.send([file])
        leaveTheApp()
        file.id = "41"
        interactor.attachments.send([file])
        leaveTheApp()

        // WHEN
        openWaitingDraft(restoredFile: file)
        interactor.deletedFiles = [file]
        interactor.attachments.send([file])
        waitUntil(5) { !interactor.replacedFiles.isEmpty }
        // THEN the copy of the phone goes out
        XCTAssertEqual(interactor.replacedFiles, [file])
        XCTAssertEqual(interactor.retriedCopy?.lastPathComponent, "some name.txt")
    }

    func test_send_shouldLookForDeletedFilesOnlyAfterSomeTime() throws {
        addTeardownBlock { Clock.reset() }
        let file = try makeFile()
        file.id = "41"
        write()
        interactor.attachments.send([file])
        interactor.deletedFiles = [file]

        // WHEN the page is open for a long time
        Clock.mockNow(Date().addingTimeInterval(601))
        testee.didTapSend.accept(WeakViewController())
        // THEN the message does not go out with a file that nobody can open
        XCTAssertEqual(interactor.replacedFiles, [file])
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(testee.isSending, false)

        // WHEN the new one is there
        interactor.deletedFiles = []
        testee.didTapSend.accept(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(interactor.deletedLookCount, 1)
    }

    func test_heldText_shouldStayUntilThePersonSendsOrRemovesTheFile() throws {
        addTeardownBlock { Clock.reset() }
        let file = try makeFile()
        file.id = "41"
        write()
        interactor.attachments.send([file])
        interactor.deletedFiles = [file]
        let newFile = try makeFile()
        interactor.restoredFile = newFile
        Clock.mockNow(Date().addingTimeInterval(601))
        XCTAssertEqual(testee.heldText, nil)

        // WHEN the message is held back
        testee.didTapSend.accept(WeakViewController())
        interactor.attachments.send([newFile])
        // THEN
        XCTAssertEqual(testee.heldText, "Not sent yet. One file is being uploaded again. Tap Send when it is ready.")

        // WHEN the upload fails
        newFile.uploadError = "some error"
        // THEN the row of the file says it
        XCTAssertEqual(testee.heldText, nil)

        // WHEN it is complete
        newFile.uploadError = nil
        newFile.id = "42"
        // THEN
        XCTAssertEqual(testee.heldText, "The file is ready. Tap Send.")

        // WHEN the person removes the file
        interactor.attachments.send([])
        // THEN
        XCTAssertEqual(testee.heldText, nil)

        // WHEN the person sends it
        interactor.attachments.send([newFile])
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(URLError(.cannotFindHost))
        // THEN
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(testee.heldText, nil)
    }

    func test_heldText_whenThereAreSeveralFiles() throws {
        addTeardownBlock { Clock.reset() }
        let files = try ["41", "42"].map { id in
            let file = try makeFile()
            file.id = id
            return file
        }
        write()
        interactor.attachments.send(files)
        interactor.deletedFiles = files
        let newFiles = [try makeFile(), try makeFile()]
        interactor.restoredFiles = newFiles
        Clock.mockNow(Date().addingTimeInterval(601))

        // WHEN one of the two is ready
        testee.didTapSend.accept(WeakViewController())
        interactor.attachments.send(newFiles)
        newFiles[0].id = "43"
        // THEN
        XCTAssertEqual(testee.heldText, "Not sent yet. 2 files are being uploaded again. Tap Send when they are ready.")

        // WHEN both are
        newFiles[1].id = "44"
        // THEN
        XCTAssertEqual(testee.heldText, "The files are ready. Tap Send.")
    }

    func test_send_whenThePageClosesBeforeTheFilesAreKnown_shouldSayThatNothingWasSent() throws {
        let answer = try sendWithFilesThatAreNotKnown()

        // WHEN
        testee.didTapCancel.accept(WeakViewController())
        answer.send((files: [], isComplete: true))

        // THEN
        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(waitingDrafts.map(\.state), [.notSent])
    }

    func test_send_whenASwipeClosesThePageBeforeTheFilesAreKnown_shouldSayThatNothingWasSent() throws {
        _ = try sendWithFilesThatAreNotKnown()

        XCTAssertEqual(testee.canCloseAtOnce, true)

        XCTAssertEqual(waitingDrafts.map(\.state), [.notSent])
    }

    func test_send_whenTheAppStopsBeforeTheFilesAreKnown_shouldSayThatNothingWasSent() throws {
        _ = try sendWithFilesThatAreNotKnown()

        leaveTheApp()

        XCTAssertEqual(interactor.sendCount, 0)
        XCTAssertEqual(waitingDrafts.map(\.state), [.notSent])
    }

    func test_send_whenTheFilesAreKnownAfterALongTime_shouldSendAndTakeTheDraftAway() throws {
        let answer = try sendWithFilesThatAreNotKnown()
        leaveTheApp()

        // WHEN the person has kept the page open
        answer.send((files: [], isComplete: true))
        interactor.answer(nil)

        // THEN
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    private func sendWithFilesThatAreNotKnown() throws -> PassthroughSubject<(files: [File], isComplete: Bool), Never> {
        addTeardownBlock { Clock.reset() }
        open(.init(fromType: .new), timeUntilSlow: 0)
        let file = try makeFile()
        file.id = "41"
        write()
        interactor.attachments.send([file])
        let answer = PassthroughSubject<(files: [File], isComplete: Bool), Never>()
        interactor.deletedAnswer = answer
        Clock.mockNow(Date().addingTimeInterval(601))
        testee.didTapSend.accept(WeakViewController())
        waitUntil(5) { testee.isSendSlow }
        return answer
    }

    func test_leftOutFile_shouldWaitAndGoOutByItselfWhenThePersonOpensIt() throws {
        let file = try makeFile()
        write()
        interactor.attachments.send([file])
        leaveTheApp()
        file.id = "41"
        interactor.attachments.send([file])

        // WHEN the server takes the message without its file
        testee.didTapSend.accept(WeakViewController())
        let parameters = try XCTUnwrap(interactor.parameters)
        interactor.didAnswer?(makeAnswerWithoutFiles(), parameters)
        interactor.answer(nil)
        // THEN only the file waits
        XCTAssertEqual(waitingDrafts.count, 1)
        XCTAssertEqual(waitingDrafts.first?.hasOnlyLeftOutFiles, true)
        XCTAssertEqual(waitingDrafts.first?.attachments.map(\.name), ["some name.txt"])

        // WHEN the person sends the file again
        Conversation.make(from: .make(id: "42", participants: [.make(id: "2")], audience: ["2"]))
        openWaitingDraft()
        XCTAssertEqual(testee.isReadOnly, true)
        XCTAssertEqual(testee.canCloseAtOnce, true)
        testee.pageDidAppear(WeakViewController())
        drainMainQueue()
        // THEN it waits for the upload
        XCTAssertEqual(interactor.sendCount, 0)
        interactor.attachments.send([file])
        waitUntil(5) { interactor.sendCount == 1 }
        XCTAssertEqual(interactor.answeredParameters?.conversationID, "42")
        XCTAssertEqual(interactor.answeredParameters?.recipientIDs, ["2"])
        XCTAssertEqual(interactor.answeredParameters?.attachmentIDs, ["41"])
        XCTAssertEqual(interactor.answeredParameters?.body, "[Attached file]")

        // WHEN it does not arrive
        interactor.answer(URLError(.cannotFindHost))
        interactor.attachments.send([file])
        drainMainQueue()
        // THEN the page does not try again by itself
        XCTAssertEqual(interactor.sendCount, 1)
        XCTAssertEqual(waitingDrafts.first?.hasOnlyLeftOutFiles, true)

        // WHEN it does
        testee.didTapSend.accept(WeakViewController())
        interactor.answer(nil)
        // THEN
        XCTAssertEqual(waitingDrafts.count, 0)
    }

    func test_send_shouldWaitUntilAFileFromCanvasIsCopied() {
        let file: File = databaseClient.insert()
        file.filename = "some name.txt"
        file.id = "some id"
        interactor.filesFromCanvas = [file]
        write()

        // WHEN the server has the file, but the copy for the message is not there yet
        file.taskID = "some task"
        interactor.attachments.send([file])
        leaveTheApp()
        // THEN
        XCTAssertEqual(testee.sendButtonActive, false)
        XCTAssertEqual(waitingDrafts.first?.attachments.first?.needsCopy, true)

        // WHEN the copy failed
        file.taskID = nil
        file.uploadError = "some error"
        // THEN
        XCTAssertEqual(testee.sendButtonActive, false)

        // WHEN it is there
        file.uploadError = nil
        leaveTheApp()
        // THEN
        XCTAssertEqual(testee.sendButtonActive, true)
        XCTAssertEqual(waitingDrafts.first?.attachments.first?.needsCopy, false)
    }

    func test_openedDraft_whenItsFileCannotComeBack_shouldKeepTheOnlyCopy() throws {
        interactor.attachments.send([try makeFile()])
        write()
        leaveTheApp()
        let copy = try XCTUnwrap(waitingDrafts.first?.attachments.first?.copy)

        // WHEN the phone is full, so the upload has no copy
        let file: File = databaseClient.insert()
        file.filename = "some name.txt"
        file.uploadError = "some error"
        openWaitingDraft(restoredFile: file)
        interactor.attachments.send([file])
        testee.bodyText = "other text"
        leaveTheApp()
        // THEN
        XCTAssertEqual(waitingDrafts.first?.content.text, "other text")
        XCTAssertEqual(waitingDrafts.first?.attachments.first?.copy, copy)
        XCTAssertEqual(copies, ["some name.txt"])
        XCTAssertEqual(testee.sendButtonActive, false)

        // WHEN the person tries again
        testee.didTapRetryFile.accept(file)
        // THEN
        XCTAssertEqual(interactor.retriedCopy?.path.hasSuffix(copy), true)

        // WHEN the person takes the file away
        interactor.attachments.send([])
        leaveTheApp()
        // THEN
        XCTAssertEqual(copies, [])
    }

    func test_openedDraft_whenItHasOnlyAFileThatIsNotBackYet_shouldStay() throws {
        interactor.attachments.send([try makeFile()])
        leaveTheApp()

        openWaitingDraft()
        leaveTheApp()

        XCTAssertEqual(waitingDrafts.first?.attachments.count, 1)
        XCTAssertEqual(copies, ["some name.txt"])
        XCTAssertEqual(testee.sendButtonActive, false)
    }

    func test_saveDraft_whenAFileCannotBeCopied_shouldSaveTheTextAndSayIt() {
        interactor.attachments.send([makeFileThatCannotBeCopied()])
        write()

        // WHEN
        testee.saveDraftButtonDidTap(WeakViewController())
        // THEN
        XCTAssertEqual(testee.isShowingFileNotSavedAlert, true)
        XCTAssertEqual(testee.isShowingNotSavedAlert, false)
        XCTAssertEqual(interactor.isReleased, false)
        XCTAssertEqual(waitingDrafts.first?.content.text, testData.text)

        // WHEN the person closes without the file
        testee.closeWithoutFileButtonDidTap(WeakViewController())
        // THEN
        XCTAssertEqual(interactor.isReleased, true)
        XCTAssertEqual(store.drafts(of: currentSession).first?.attachments.map(\.name), ["some name.txt"])
    }

    func test_openedDraft_whenAFileIsGone_shouldSayItAndNotSendWithoutIt() {
        interactor.attachments.send([makeFileThatCannotBeCopied()])
        write()
        testee.saveDraftButtonDidTap(WeakViewController())
        testee.closeWithoutFileButtonDidTap(WeakViewController())

        // WHEN
        let row: File = databaseClient.insert()
        row.filename = "some name.txt"
        row.uploadError = "some error"
        openWaitingDraft(restoredFile: row)
        interactor.attachments.send([row])
        // THEN
        XCTAssertEqual(interactor.restored.map(\.name), ["some name.txt"])
        XCTAssertEqual(testee.isGone(row), true)
        XCTAssertEqual(testee.sendButtonActive, false)

        // WHEN the person closes and opens it again
        leaveTheApp()
        // THEN the draft still knows the name
        XCTAssertEqual(waitingDrafts.first?.attachments.map(\.name), ["some name.txt"])

        // WHEN the person adds it again, and the phone is still full
        interactor.addedFile = nil
        testee.addFile(url: root.appendingPathComponent("some name.txt"))
        // THEN the row stays, and the message does not go out without its file
        XCTAssertEqual(interactor.removedFiles, [])
        XCTAssertEqual(testee.sendButtonActive, false)
        XCTAssertEqual(testee.isShowingFileNotAddedAlert, true)

        // WHEN there is room, and the person adds another file, and then the same one again
        let addedFile: File = databaseClient.insert()
        interactor.addedFile = addedFile
        testee.addFile(url: root.appendingPathComponent("other name.txt"))
        XCTAssertEqual(interactor.removedFiles, [])
        testee.addFile(url: root.appendingPathComponent("some name.txt"))
        // THEN
        XCTAssertEqual(interactor.removedFiles, [row])

        // WHEN the row is away
        interactor.attachments.send([])
        // THEN
        XCTAssertEqual(testee.sendButtonActive, true)
    }

    func test_addFile_whenTheAppHasGivenTheName_shouldNotTakeItForTheOneThatIsGone() {
        let row: File = databaseClient.insert()
        row.filename = "Picture.jpg"
        row.uploadError = "some error"
        interactor.attachments.send([row])
        XCTAssertEqual(testee.isGone(row), true)

        let newFile: File = databaseClient.insert()
        interactor.addedFile = newFile
        testee.addFile(url: root.appendingPathComponent("Picture.jpg"))

        XCTAssertEqual(interactor.removedFiles, [])
    }

    func test_isGone_whenThereIsACopy_shouldBeFalse() throws {
        let file = try makeFile()
        XCTAssertEqual(testee.isGone(file), false)

        // WHEN the server has it
        file.localFileURL = nil
        XCTAssertEqual(testee.isGone(file), true)
        file.id = "some id"
        // THEN
        XCTAssertEqual(testee.isGone(file), false)
    }

    func test_draft_whenThePageHasClosed_shouldNotLoseItsFiles() throws {
        interactor.attachments.send([try makeFile()])
        testee.saveDraftButtonDidTap(WeakViewController())

        // WHEN the uploads stop and their rows go away
        interactor.attachments.send([])
        leaveTheApp()

        // THEN
        XCTAssertEqual(waitingDrafts.first?.attachments.count, 1)
    }

    // MARK: - Private helpers

    private func write() {
        testee.selectedRecipients.send([testData.recipient])
        testee.subject = testData.subject
        testee.bodyText = testData.text + testee.bodyText
    }

    /// A file has the place of the folder, so nothing can be written there.
    private func fillThePhone() throws {
        let place = root.appendingPathComponent("full")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: place)
        store = .init(place: .init(root: place, oldDatabaseFolder: root, oldUploads: root))
        open(.init(fromType: .new), timeUntilSlow: 0)
    }

    /// The person of the tests is "1", and nobody gets an answer of their own.
    private func makeAnswerWithoutFiles() -> APIConversation {
        .make(
            id: "42",
            participants: [.make(id: "2")],
            audience: ["2"],
            messages: [.make(id: "8", author_id: currentSession.userID, attachments: [], participating_user_ids: ["2", ID(currentSession.userID)])]
        )
    }

    private func leaveTheApp() {
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    private func open(_ options: ComposeMessageOptions, restoredFile: File? = nil, timeUntilSlow: TimeInterval = 10) {
        testee = nil
        interactor = .init()
        interactor.restoredFile = restoredFile
        testee = .init(
            options: options,
            interactor: interactor,
            scheduler: .immediate,
            recipientInteractor: RecipientInteractorMock(),
            inboxSettingsInteractor: settings,
            studentAccessInteractor: StudentAccessInteractorMock(),
            env: environment,
            draftStore: store,
            draftWatcher: watcher,
            sendCenter: sendCenter,
            timeUntilSlow: timeUntilSlow,
            familyInteractor: familyInteractor,
            groupInteractor: groupInteractor,
            playSuccess: {}
        )
    }

    private func openWaitingDraft(restoredFile: File? = nil) {
        testee = nil
        guard let draft = store.drafts(of: currentSession).first else { return XCTFail("No draft") }
        open(.init(draft: draft), restoredFile: restoredFile)
    }

    /// On the phone, also while the page has it open.
    private var waitingDrafts: [MessageDraft] {
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        return files
            .filter { $0.lastPathComponent == "draft.json" }
            .compactMap { try? JSONDecoder().decode(MessageDraft.self, from: Data(contentsOf: $0)) }
    }

    private var copies: [String] {
        let files = FileManager.default.enumerator(at: root.appendingPathComponent("Drafts"), includingPropertiesForKeys: nil)
        return (files?.allObjects as? [URL] ?? []).map(\.lastPathComponent).filter { $0.hasSuffix(".txt") }
    }

    private func makeFileThatCannotBeCopied() -> File {
        let file: File = databaseClient.insert()
        file.filename = "some name.txt"
        file.localFileURL = root.appendingPathComponent("not there.txt")
        return file
    }

    private func makeFile() throws -> File {
        let url = root.appendingPathComponent("source/some name.txt")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("some data".utf8).write(to: url)
        let file: File = databaseClient.insert()
        file.filename = url.lastPathComponent
        file.localFileURL = url
        try databaseClient.save()
        return file
    }
}

private final class DraftInteractorMock: ComposeMessageInteractor {
    let attachments = CurrentValueSubject<[File], Never>([])
    let didUploadFiles = PassthroughSubject<Result<Void, Error>, Never>()
    var didAnswer: ((APIConversation, MessageParameters) -> Void)?

    var outcomes: [SendAttempt.Outcome] = []
    private(set) var sendCount = 0
    private(set) var lookCount = 0
    private(set) var answeredParameters: MessageParameters?
    private(set) var parameters: MessageParameters?
    var restoredFile: File?
    var restoredFiles: [File] = []
    /// Nil if the phone is full.
    var addedFile: File?
    var filesFromCanvas: [File] = []
    private(set) var retriedCopy: URL?
    private(set) var removedFiles: [File] = []
    private(set) var restored: [MessageDraft.Attachment] = []
    private(set) var isReleased = false
    private(set) var isCancelled = false
    private var promise: ((Result<URLResponse?, Error>) -> Void)?

    /// - parameters:
    ///   - error: Nil if the server has taken the message.
    func answer(_ error: Error?) {
        promise?(error.map { .failure($0) } ?? .success(nil))
    }

    func createConversation(parameters: MessageParameters) -> Future<URLResponse?, Error> {
        sendCount += 1
        self.parameters = parameters
        return Future { self.promise = $0 }
    }

    func addConversationMessage(parameters: MessageParameters) -> Future<URLResponse?, Error> {
        answeredParameters = parameters
        return createConversation(parameters: parameters)
    }

    /// Set if the server needs a long time for its answer.
    var outcomeAnswer: PassthroughSubject<[SendAttempt.Outcome], Error>?

    func outcomes(of attempts: [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error> {
        lookCount += 1
        if let outcomeAnswer { return outcomeAnswer.eraseToAnyPublisher() }
        return Just(outcomes).setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    func restore(_ attachment: MessageDraft.Attachment, copy: URL?) -> File? {
        restored.append(attachment)
        return restoredFile
    }

    var deletedFiles: [File] = []
    /// Set if the server needs a long time for its answer.
    var deletedAnswer: PassthroughSubject<(files: [File], isComplete: Bool), Never>?
    private(set) var deletedLookCount = 0
    private(set) var replacedFiles: [File] = []

    func deletedFiles(among files: [File]) -> AnyPublisher<(files: [File], isComplete: Bool), Never> {
        deletedLookCount += 1
        if let deletedAnswer { return deletedAnswer.eraseToAnyPublisher() }
        return Just((files: files.filter { deletedFiles.contains($0) }, isComplete: true)).eraseToAnyPublisher()
    }

    func replaceDeleted(file: File, copy: URL?) -> File? {
        replacedFiles.append(file)
        retriedCopy = copy
        return restoredFiles.isEmpty ? restoredFile : restoredFiles.removeFirst()
    }

    func isFromCanvas(_ file: File) -> Bool { filesFromCanvas.contains(file) }
    func release() { isReleased = true }
    func cancel() { isCancelled = true }
    func addFile(url: URL) -> File? { addedFile }
    func addFile(file: File) {}
    func retry(file: File, copy: URL?) { retriedCopy = copy }
    func removeFile(file: File) { removedFiles.append(file) }
}

private final class GroupReceiversInteractorMock: GroupReceiversInteractor {
    var groups: [Recipient] = []
    var askCount = 0

    func groups(in context: Context?) -> AnyPublisher<[Recipient], Never> {
        askCount += 1
        return Just(groups).eraseToAnyPublisher()
    }
}

private final class FamilyInteractorStub: FamilyInteractor {
    /// Nil if the server does not answer.
    var receivers: FamilyReceivers?
    /// The answer does not come before the end of the test.
    var isSlow = false

    func receivers(for recipients: [Recipient], in course: Context) -> AnyPublisher<FamilyReceivers, Error> {
        if isSlow { return Empty(completeImmediately: false).eraseToAnyPublisher() }
        guard let receivers else { return Fail(error: URLError(.timedOut)).eraseToAnyPublisher() }
        return Just(receivers).setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    /// Nil if the server does not answer.
    var guardianIDs: [String: Set<String>]?

    /// Nil if the server does not answer.
    var logins: [String: Bool]?

    func logins(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Bool], Error> {
        guard let logins else { return Empty().eraseToAnyPublisher() }
        return Just(logins.filter { pupilIDs.contains($0.key) }).setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    /// Set if the server needs a long time for its answer.
    var lateGuardianIDs: PassthroughSubject<[String: Set<String>], Error>?

    func guardianIDs(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Set<String>], Error> {
        if let lateGuardianIDs { return lateGuardianIDs.eraseToAnyPublisher() }
        guard let guardianIDs else { return Fail(error: URLError(.timedOut)).eraseToAnyPublisher() }
        return Just(guardianIDs).setFailureType(to: Error.self).eraseToAnyPublisher()
    }
}

private final class DraftSettingsInteractorMock: InboxSettingsInteractor {
    let state = CurrentValueSubject<StoreState, Never>(.data)
    let signature = CurrentValueSubject<(useSignature: Bool, String?), Never>((false, nil))
    let settings = CurrentValueSubject<CDInboxSettings?, Never>(nil)
    let environmentSettings = CurrentValueSubject<CDEnvironmentSettings?, Never>(nil)
    let isFeatureEnabled = CurrentValueSubject<Bool, Never>(false)

    func refresh() {}

    func updateInboxSettings(inboxSettings: CDInboxSettings) -> AnyPublisher<Void, Error> {
        Just(()).setFailureType(to: Error.self).eraseToAnyPublisher()
    }
}
