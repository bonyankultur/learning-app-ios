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

final class TalkFieldViewModelTests: CoreTestCase {

    private static let testData = (
        me: "7",
        text: "some text",
        pupil: "20",
        guardian: "30",
        guardian2: "31",
        signature: "some signature",
        now: Date.make(year: 2025, month: 9, day: 15, hour: 12)
    )
    private lazy var testData = Self.testData

    private var testee: TalkFieldViewModel!
    private var receivers: TalkReceivers!
    private var families: FamilyInteractorStub!
    /// One for each message.
    private var interactors: [MessageInteractorStub] = []
    private var store: MessageDraftStore!
    private var watcher: MessageDraftWatcher!
    private var conversation: Conversation!
    private var didSendCount = 0
    private let page = WeakViewController(UIViewController())
    private var root: URL { workingDirectory.appendingPathComponent("TalkFieldViewModelTests", isDirectory: true) }

    override func setUp() {
        super.setUp()
        store = .init(place: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
        watcher = .init(store: store, processManager: MockProcessManager()) { _, _, _ in Empty().eraseToAnyPublisher() }
        families = .init()
        conversation = makeConversation(gotIt: ["20", "30", "31"])
        openPage()
    }

    override func tearDown() {
        testee = nil
        receivers = nil
        families = nil
        interactors = []
        store = nil
        watcher = nil
        Clock.reset()
        conversation = nil
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    // MARK: - Send

    func test_case1_send_shouldGoToThePeopleOfTheLineAndFreeTheField() {
        write()
        XCTAssertEqual(testee.hasContent, true)
        XCTAssertEqual(testee.hasSent, false)

        // WHEN
        send()
        // THEN
        XCTAssertEqual(testee.hasSent, true)
        XCTAssertEqual(interactors[0].sent.map { $0.recipientIDs.sorted() }, [["20", "30", "31"]])
        XCTAssertEqual(interactors[0].sent.first?.body, testData.text)
        XCTAssertEqual(interactors[0].sent.first?.conversationID, "1")
        XCTAssertEqual(testee.compose?.bodyText, "")
        XCTAssertEqual(testee.hasContent, false)
        // The bubble shows it from here
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.waiting])
        XCTAssertEqual(interactors[0].isReleased, true)
        XCTAssertEqual(interactors.count, 2)

        // WHEN the same button is pressed once more
        send()
        // THEN
        XCTAssertEqual(interactors.map(\.sent.count), [1, 0])

        // WHEN the server has it
        interactors[0].answer(nil)
        // THEN
        waitUntil(5) { store.drafts(of: currentSession).isEmpty }
    }

    func test_send_whileAnOlderOneWaits_shouldSendTheNextOneToo() {
        write("text 1")
        send()
        write("text 2")
        send()

        // It waits for its turn, and the field is free
        XCTAssertEqual(interactors.flatMap(\.sent).map(\.body), ["text 1"])
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.waiting, .waiting])
        XCTAssertEqual(testee.compose?.bodyText, "")

        // WHEN
        interactors[0].answer(nil)
        // THEN
        waitUntil(5) { interactors.flatMap(\.sent).count == 2 }
        XCTAssertEqual(interactors.flatMap(\.sent).map(\.body), ["text 1", "text 2"])
    }

    func test_send_theSameTextAgain_shouldKnowWhichOneHasArrived() throws {
        write()
        send()
        write()
        send()

        // WHEN the server has the first one
        interactors[0].didAnswer?(makeAnswer(id: "8"), interactors[0].sent[0])
        interactors[0].answer(nil)
        // THEN the second one still waits, and it does not take that message for itself
        waitUntil(5) { store.drafts(of: currentSession).count == 1 }
        let second = try XCTUnwrap(store.drafts(of: currentSession).first?.attempts.first)
        XCTAssertEqual(second.otherMessageIDs?.contains("8"), true)
        XCTAssertEqual(second.search(inAnswered: makeAnswer(id: "8"), userID: currentSession.userID, serverClock: 0).outcome, .notSent)
        XCTAssertEqual(second.search(inAnswered: makeAnswer(id: "9"), userID: currentSession.userID, serverClock: 0).outcome, .sent)
    }

    func test_send_withALineOfBefore_shouldSendNothing() {
        write()
        let earlierLine = TalkLine(of: receivers)
        receivers.didShow(earlierLine)

        // WHEN somebody has left
        update(makeConversation(people: ["20", "30"], gotIt: ["20", "30"]))
        testee.send(earlierLine, from: page)
        // THEN
        XCTAssertEqual(interactors[0].sent.count, 0)
        XCTAssertEqual(testee.compose?.bodyText, testData.text)

        // WHEN
        send()
        // THEN
        XCTAssertEqual(interactors[0].sent.map { $0.recipientIDs.sorted() }, [["20", "30"]])
    }

    func test_send_toTheOneWhoWroteAlone_shouldLeaveTheGuardiansOut() {
        conversation = makeConversation(gotIt: ["20"])
        openPage()
        write()

        send()

        XCTAssertEqual(interactors.last(where: { !$0.sent.isEmpty })?.sent.map(\.recipientIDs), [["20"]])
        XCTAssertEqual(store.drafts(of: currentSession).first?.content.recipients.flatMap(\.ids), ["20"])
    }

    func test_send_toSeveralFamilies_shouldShowTheNamesFirst() {
        families.guardians = ["20": ["30"], "21": ["31"]]
        conversation = makeConversation(people: ["20", "21", "30", "31"], gotIt: ["20", "21", "30", "31"])
        openPage()
        write()
        receivers.chooseReplyAll()

        // WHEN
        send()
        // THEN
        XCTAssertEqual(testee.openedNames, .toSend)
        XCTAssertEqual(interactors.flatMap(\.sent).count, 0)

        // WHEN the list stands there
        receivers.didOpenNames(TalkLine(of: receivers), in: "1")
        send()
        // THEN
        XCTAssertEqual(testee.openedNames, nil)
        XCTAssertEqual(interactors.flatMap(\.sent).map { $0.recipientIDs.sorted() }, [["20", "21", "30", "31"]])
    }

    func test_canAddFiles_whenOnlyAChildWithoutALoginIsThere_shouldBeFalse() {
        conversation = makeConversation(people: ["20"], gotIt: ["20"], writerID: testData.me)
        openPage()
        XCTAssertEqual(testee.canAddFiles, true)

        families.hasLogin = false
        openPage()
        XCTAssertEqual(testee.canAddFiles, false)
    }

    func test_needsFullHeight_shouldBeFromFourPeopleOnOrThreeInTwoParts() {
        XCTAssertEqual(TalkFieldViewModel.needsFullHeight(receivers: 3, others: 0), false)
        XCTAssertEqual(TalkFieldViewModel.needsFullHeight(receivers: 1, others: 1), false)
        XCTAssertEqual(TalkFieldViewModel.needsFullHeight(receivers: 1, others: 2), true)
        XCTAssertEqual(TalkFieldViewModel.needsFullHeight(receivers: 4, others: 0), true)
    }

    // MARK: - A file that the server looks for first

    func test_case17_whileTheFileIsLookedFor_shouldShowThePeopleOfThisMessage() throws {
        try pressWithAFileToLookFor()
        // The list is the one of the next message already
        XCTAssertEqual(receivers.people.map(\.id), ["20"])
        XCTAssertEqual(testee.compose?.isSending, true)
        XCTAssertEqual(testee.pressedLine?.receiverIDs, ["20", "21", "30", "31"])
        testee.openNames()
        XCTAssertEqual(testee.openedNames, nil)

        // WHEN the file is there
        let interactor = try XCTUnwrap(interactors.last)
        interactor.deleted.send((files: [], isComplete: true))
        // THEN
        XCTAssertEqual(interactor.sent.map { $0.recipientIDs.sorted() }, [["20", "21", "30", "31"]])
        XCTAssertEqual(interactor.sent.first?.attachmentIDs, ["8"])
        XCTAssertEqual(testee.pressedLine, nil)
        XCTAssertEqual(testee.compose?.bodyText, "")
        XCTAssertEqual(testee.compose?.attachments, [])
    }

    func test_case17_whenTheFileIsGone_shouldKeepTheMessageAndItsPeople() throws {
        try pressWithAFileToLookFor()
        let interactor = try XCTUnwrap(interactors.last)

        interactor.deleted.send((files: interactor.attachments.value, isComplete: true))

        XCTAssertEqual(interactor.sent.count, 0)
        XCTAssertEqual(testee.pressedLine, nil)
        XCTAssertEqual(testee.compose?.isSending, false)
        XCTAssertEqual(testee.compose?.bodyText, testData.text)
        XCTAssertEqual(receivers.people.map(\.id), ["20", "21", "30", "31"])
    }

    // MARK: - Record

    func test_canRecord_rightAfterASend_shouldBeFalse() {
        Clock.mockNow(testData.now)
        XCTAssertEqual(testee.canRecord, true)

        write()
        send()
        XCTAssertEqual(testee.canRecord, false)

        Clock.mockNow(testData.now.addingTimeInterval(0.5))
        XCTAssertEqual(testee.canRecord, true)
    }

    // MARK: - When it does not go well

    func test_case11_whenTheServerRefuses_shouldKeepTheMessageWithItsOwnPeople() {
        write()
        send()
        interactors[0].answer(NSError.instructureError("some message", code: HttpError.badRequest))

        waitUntil(5) { store.drafts(of: currentSession).map(\.state) == [.notSent] }
        XCTAssertEqual(store.drafts(of: currentSession).first?.content.recipients.flatMap(\.ids).sorted(), ["20", "30", "31"])
        XCTAssertEqual(testee.compose?.bodyText, "")
        XCTAssertEqual(testee.compose?.isShowingErrorDialog, false)
    }

    func test_send_whenThePhoneIsFull_shouldKeepTheTextInTheFieldUntilTheAnswer() throws {
        try fillThePhone()
        openPage()
        let compose = testee.compose
        write()

        // WHEN
        send()
        // THEN nobody else would know of the message
        XCTAssertEqual(testee.compose === compose, true)
        XCTAssertEqual(testee.compose?.isSending, true)
        XCTAssertEqual(testee.compose?.bodyText, testData.text)

        // WHEN
        interactors.last?.answer(nil)
        // THEN
        XCTAssertEqual(testee.compose === compose, false)
        XCTAssertEqual(testee.compose?.bodyText, "")
        XCTAssertEqual(didSendCount, 1)
    }

    func test_send_whenThePhoneIsFullAndTheServerRefuses_shouldKeepTheChoiceOfThePerson() throws {
        try fillThePhone()
        conversation = makeConversation(gotIt: ["20"])
        openPage()
        receivers.chooseReplyAll()
        write()
        send()

        interactors.last?.answer(NSError.instructureError("some message", code: HttpError.badRequest))

        XCTAssertEqual(testee.compose?.isShowingNotSentAlert, true)
        // Its button would send without the line
        XCTAssertEqual(testee.compose?.isShowingErrorDialog, false)
        XCTAssertEqual(testee.compose?.bodyText, testData.text)
        XCTAssertEqual(receivers.people.map(\.id), ["20", "30", "31"])
        XCTAssertEqual(testee.compose?.recipients.flatMap(\.ids), ["20", "30", "31"])
    }

    func test_sendAnyway_onAFullPhone_shouldGoOnlyToThoseWhoAreStillThere() throws {
        try fillThePhone()
        for (outcome, hasLeft) in [(.notSent, false), (.notSent, true), (.unclear, false), (.unclear, true)] as [(SendAttempt.Outcome, Bool)] {
            conversation = makeConversation(gotIt: ["20", "30", "31"])
            openPage()
            write()
            send()
            let compose = try XCTUnwrap(testee.compose)
            let interactor = try XCTUnwrap(interactors.last)
            interactor.outcomes = [outcome]
            // Nobody knows if the server has it, so the page asks the person
            interactor.answer(URLError(.timedOut))
            XCTAssertEqual(outcome == .notSent ? compose.isShowingNoAnswerAlert : compose.isShowingSendAgainDialog, true)

            // WHEN
            if hasLeft { update(makeConversation(people: ["20", "30"], gotIt: ["20", "30"])) }
            if outcome == .notSent { compose.sendAnywayButtonDidTap() } else { compose.sendAgainAlert.notifyCompletion(isConfirmed: true) }
            // THEN
            XCTAssertEqual(interactor.sent.count, hasLeft ? 1 : 2, "\(outcome)")
            XCTAssertEqual(compose.isShowingNotSentAlert, hasLeft, "\(outcome)")
            XCTAssertEqual(compose.bodyText, testData.text)
            XCTAssertEqual(receivers.people.map(\.id), hasLeft ? ["20", "30"] : ["20", "30", "31"])
        }
    }

    // MARK: - The way back

    func test_leave_whenThePhoneIsFull_shouldAskFirst() throws {
        try fillThePhone()
        openPage()
        let talk = makePage()
        let navigation = CoreNavigationController(rootViewController: UIViewController())
        navigation.pushViewController(talk, animated: false)
        var leaveCount = 0

        // WHEN nothing is written
        UnsentPages.askBeforeLeaving(navigation, env: environment) { leaveCount += 1 }
        // THEN
        XCTAssertEqual(leaveCount, 1)
        XCTAssertEqual(UnsentPages.canHoldAnAnswer(talk), false)

        // WHEN the text cannot be saved
        write()
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertEqual(testee.compose?.isSaveFailing, true)
        UnsentPages.watchTheWayBack(of: talk, env: environment)
        UnsentPages.askBeforeLeaving(navigation, env: environment) { leaveCount += 1 }
        // THEN
        XCTAssertEqual(leaveCount, 1)
        XCTAssertNotNil(talk.navigationItem.backAction)
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, "The message cannot be saved, because the storage is full.")
        let close = try XCTUnwrap(alert.actions.last as? AlertAction)
        close.handler?(close)
        XCTAssertEqual(leaveCount, 2)
    }

    func test_leave_onAFullPhone_shouldAskFromTheFirstLetterOn() throws {
        try fillThePhone()
        openPage()
        XCTAssertEqual(testee.compose?.isSaveFailing, false)

        write("t")
        drainMainQueue()

        XCTAssertEqual(testee.compose?.isSaveFailing, true)
    }

    func test_changeOfUser_whenATabHasATextThatIsNotSaved_shouldSayThatItIsLost() throws {
        try fillThePhone()
        openPage()
        let navigation = CoreNavigationController(rootViewController: makePage())
        var losses: [UnsentPages.Loss] = []

        UnsentPages.addDiscussions(to: .nothing, in: [navigation], env: environment) { losses.append($0) }
        XCTAssertEqual(losses, [.nothing])

        write()
        drainMainQueue()
        UnsentPages.addDiscussions(to: .nothing, in: [navigation], env: environment) { losses.append($0) }
        XCTAssertEqual(losses, [.nothing, .unknown])
    }

    func test_leave_whenTheTextIsSaved_shouldNotAsk() {
        write()
        let talk = makePage()
        var leaveCount = 0

        UnsentPages.askBeforeLeaving(talk, env: environment) { leaveCount += 1 }

        XCTAssertEqual(leaveCount, 1)
        XCTAssertEqual(talk.keepsUnsentWork, true)
        XCTAssertEqual(testee.compose?.isSaveFailing, false)
    }

    // MARK: - Drafts

    func test_close_shouldKeepTheTextAndTheNextPageShouldOpenWithIt() {
        write()
        receivers.chooseReplyAll()

        // WHEN
        testee.close()
        // THEN
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.draft])
        XCTAssertEqual(receivers.people, [])

        // WHEN
        conversation = makeConversation(gotIt: ["20"])
        openPage()
        // THEN it keeps its own people
        XCTAssertEqual(testee.compose?.bodyText, testData.text)
        XCTAssertEqual(testee.hasContent, true)
        XCTAssertEqual(receivers.people.map(\.id), ["20", "30", "31"])
        // One page writes into it
        XCTAssertEqual(store.drafts(of: currentSession).count, 0)
    }

    func test_earlierText_shouldMoveIntoTheEmptyField() {
        var moveCount = 0
        openPage(earlierText: .init(text: "some earlier text") { moveCount += 1 })

        XCTAssertEqual(testee.compose?.bodyText, "some earlier text")
        XCTAssertEqual(testee.hasContent, true)
        XCTAssertEqual(moveCount, 1)
        XCTAssertEqual(store.allDrafts(of: currentSession).map(\.content.text), ["some earlier text"])

        // WHEN it goes out
        send()
        // THEN the next message begins empty
        XCTAssertEqual(testee.compose?.bodyText, "")
    }

    func test_earlierText_whenTheConversationHasADraft_shouldStayWhereItIs() {
        write()
        testee.close()
        var moveCount = 0

        openPage(earlierText: .init(text: "some earlier text") { moveCount += 1 })

        XCTAssertEqual(testee.compose?.bodyText, testData.text)
        XCTAssertEqual(moveCount, 0)
    }

    func test_earlierText_whenThePhoneIsFull_shouldNotLoseItsDraft() throws {
        try fillThePhone()
        var moveCount = 0

        openPage(earlierText: .init(text: "some earlier text") { moveCount += 1 })

        XCTAssertEqual(testee.compose?.bodyText, "some earlier text")
        XCTAssertEqual(moveCount, 0)
    }

    func test_close_whenNothingIsWritten_shouldLeaveNoDraft() {
        receivers.chooseReplyAll()
        receivers.chooseReply()

        testee.close()

        XCTAssertEqual(store.drafts(of: currentSession).count, 0)
    }

    func test_close_whenAnotherUserComes_shouldKeepTheTextAndSendNothingMore() {
        write()

        UnsentPages.willCloseForAnotherUser(env: environment)
        send()

        XCTAssertEqual(store.drafts(of: currentSession).map(\.content.text), [testData.text])
        XCTAssertEqual(interactors[0].sent.count, 0)
    }

    func test_open_shouldHaveNoSignature() {
        XCTAssertEqual(testee.compose?.bodyText, "")
        XCTAssertEqual(testee.hasContent, false)
    }

    func test_lastDraft_shouldBeTheNewestThatIsNotSent() throws {
        try save("1", conversationID: "1", minutes: 1)
        try save("2", conversationID: "1", minutes: 2)
        try save("3", conversationID: "2", minutes: 3)
        try save("4", conversationID: "1", minutes: 4, kind: .forward)
        try save("5", conversationID: "1", minutes: 5, isSendFailed: true)

        XCTAssertEqual(store.lastDraft(inConversation: "1", of: currentSession)?.id, "2")
    }

    // MARK: - Private helpers

    private func save(_ id: String, conversationID: String, minutes: Double, kind: MessageDraft.Kind = .reply, isSendFailed: Bool = false) throws {
        let changedAt = Clock.now.addingTimeInterval(minutes * 60)
        var draft = MessageDraft.make(id: id, session: currentSession, kind: kind, conversationID: conversationID, changedAt: changedAt)
        draft.isSendFailed = isSendFailed
        try store.save(draft, of: currentSession)
    }

    private func write(_ text: String? = nil) {
        testee.compose?.bodyText = text ?? testData.text
    }

    /// As the page does it: the button gives back the line with which it was drawn.
    private func send() {
        let line = TalkLine(of: receivers)
        receivers.didShow(line)
        testee.send(line, from: page)
    }

    private func openPage(earlierText: TalkFieldViewModel.EarlierText? = nil) {
        testee = nil
        receivers = TalkReceivers(myID: testData.me, reader: .teacher, interactor: families, isBusy: { false }, scheduler: .immediate)
        testee = TalkFieldViewModel(
            receivers: receivers,
            lastDraft: { [unowned self] in store.lastDraft(inConversation: $0, of: currentSession) },
            makeCompose: { [unowned self] in makeCompose($0) },
            didSend: { [unowned self] in didSendCount += 1 }
        )
        testee.earlierText = earlierText
        update(conversation)
    }

    /// To two families, with a file that the server was asked about too long ago.
    private func pressWithAFileToLookFor() throws {
        families.guardians = ["20": ["30"], "21": ["31"]]
        conversation = makeConversation(people: ["20", "21", "30", "31"], gotIt: ["20", "21", "30", "31"])
        Clock.mockNow(testData.now)
        openPage()
        write()
        let file: File = databaseClient.insert()
        file.id = "8"
        file.filename = "some name.pdf"
        interactors.last?.attachments.send([file])
        receivers.chooseReplyAll()
        receivers.didOpenNames(TalkLine(of: receivers), in: "1")
        Clock.mockNow(testData.now.addingTimeInterval(3600))
        send()
    }

    private func makePage() -> CoreHostingController<TalkView> {
        let details = MessageDetailsViewModel(
            interactor: MessageDetailsInteractorLive(env: environment, conversationID: "1"),
            studentAccessInteractor: StudentAccessInteractorMock(),
            myID: testData.me,
            allowArchive: true,
            env: environment
        )
        let model = TalkViewModel(details: details, receivers: receivers, field: testee, myID: testData.me, reader: .teacher, draftWatcher: watcher)
        return CoreHostingController(TalkView(model: model), env: environment)
    }

    private func makeAnswer(id: String) -> APIConversation {
        let people = [ID(currentSession.userID), "20", "30", "31"]
        return .make(id: "1", messages: [
            .make(id: id, body: testData.text, author_id: currentSession.userID, attachments: [], participating_user_ids: people)
        ])
    }

    private func update(_ conversation: Conversation) {
        receivers.update(conversation)
        testee.open(in: conversation)
    }

    private func makeCompose(_ options: ComposeMessageOptions) -> ComposeMessageViewModel {
        let interactor = MessageInteractorStub()
        interactors.append(interactor)
        return ComposeMessageViewModel(
            options: options,
            interactor: interactor,
            scheduler: .immediate,
            recipientInteractor: RecipientInteractorMock(),
            inboxSettingsInteractor: SettingsStub(signature: testData.signature),
            studentAccessInteractor: StudentAccessInteractorMock(),
            env: environment,
            draftStore: store,
            draftWatcher: watcher,
            familyInteractor: families,
            playSuccess: {}
        )
    }

    private func makeConversation(people: [String] = ["20", "30", "31"], gotIt: [String], writerID: String = "20") -> Conversation {
        let roles = ["2": "StudentEnrollment", "3": "ObserverEnrollment"]
        let participants = people.map { id in
            APIConversationParticipant.make(id: id, name: "name \(id)", common_courses: ["42": [roles[String(id.prefix(1))] ?? ""]])
        }
        return Conversation.make(
            from: .make(
                id: "1",
                participants: participants + [.make(id: testData.me, common_courses: [:])],
                audience: people,
                context_code: "course_42",
                messages: [.make(id: "1", author_id: writerID, participating_user_ids: (gotIt + [testData.me]).map { ID($0) })]
            ),
            in: databaseClient
        )
    }

    /// A file has the place of the folder, so nothing can be written there.
    private func fillThePhone() throws {
        let place = root.appendingPathComponent("full")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: place)
        store = .init(place: .init(root: place, oldDatabaseFolder: root, oldUploads: root))
    }
}

private final class MessageInteractorStub: ComposeMessageInteractor {
    let attachments = CurrentValueSubject<[File], Never>([])
    let didUploadFiles = PassthroughSubject<Result<Void, Error>, Never>()
    var didAnswer: ((APIConversation, MessageParameters) -> Void)?
    private(set) var sent: [MessageParameters] = []
    private(set) var isReleased = false
    private var promise: ((Result<URLResponse?, Error>) -> Void)?

    /// - parameters:
    ///   - error: Nil if the server has taken the message.
    func answer(_ error: Error?) {
        promise?(error.map { .failure($0) } ?? .success(nil))
    }

    func createConversation(parameters: MessageParameters) -> Future<URLResponse?, Error> {
        XCTFail("An answer stays in its conversation")
        return Future { $0(.success(nil)) }
    }

    func addConversationMessage(parameters: MessageParameters) -> Future<URLResponse?, Error> {
        sent.append(parameters)
        return Future { self.promise = $0 }
    }

    var outcomes: [SendAttempt.Outcome] = []
    func outcomes(of attempts: [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error> {
        Just(outcomes).setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    /// The answer about the files at the press.
    let deleted = PassthroughSubject<(files: [File], isComplete: Bool), Never>()
    func restore(_ attachment: MessageDraft.Attachment, copy: URL?) -> File? { nil }
    func deletedFiles(among files: [File]) -> AnyPublisher<(files: [File], isComplete: Bool), Never> { deleted.eraseToAnyPublisher() }
    func replaceDeleted(file: File, copy: URL?) -> File? { nil }
    func isFromCanvas(_ file: File) -> Bool { false }
    func release() { isReleased = true }
    func cancel() {}
    func addFile(url: URL) -> File? { nil }
    func addFile(file: File) {}
    func retry(file: File, copy: URL?) {}
    func removeFile(file: File) {}
}

private final class FamilyInteractorStub: FamilyInteractor {
    var guardians: [String: Set<String>] = ["20": ["30", "31"]]
    var hasLogin = true

    func receivers(for recipients: [Recipient], in context: Context) -> AnyPublisher<FamilyReceivers, Error> {
        Empty().eraseToAnyPublisher()
    }

    func logins(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Bool], Error> {
        Just(["20": hasLogin, "21": hasLogin]).setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    func guardianIDs(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Set<String>], Error> {
        Just(guardians).setFailureType(to: Error.self).eraseToAnyPublisher()
    }
}

private final class SettingsStub: InboxSettingsInteractor {
    let state = CurrentValueSubject<StoreState, Never>(.data)
    let signature: CurrentValueSubject<(useSignature: Bool, String?), Never>
    let settings = CurrentValueSubject<CDInboxSettings?, Never>(nil)
    let environmentSettings = CurrentValueSubject<CDEnvironmentSettings?, Never>(nil)
    let isFeatureEnabled = CurrentValueSubject<Bool, Never>(false)

    init(signature: String) {
        self.signature = .init((true, signature))
    }

    func refresh() {}

    func updateInboxSettings(inboxSettings: CDInboxSettings) -> AnyPublisher<Void, Error> {
        Just(()).setFailureType(to: Error.self).eraseToAnyPublisher()
    }
}
