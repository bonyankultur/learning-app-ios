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

/// Who gets the first message to a guardian. It must be this one person, whatever happens.
final class NewTalkViewModelTests: CoreTestCase {

    private static let testData = (
        guardian: "30",
        name: "some name",
        text: "some text",
        courseName: "some class",
        course: Context.course("42")
    )
    private lazy var testData = Self.testData

    private var testee: NewTalkViewModel!
    private var interactor: MessageInteractorStub!
    private var store: MessageDraftStore!
    private var watcher: MessageDraftWatcher!
    private var ends: [TalkFieldViewModel.NewTalkEnd] = []
    private let page = WeakViewController(UIViewController())
    private var root: URL { workingDirectory.appendingPathComponent("NewTalkViewModelTests", isDirectory: true) }

    override func setUp() {
        super.setUp()
        environment.app = .teacher
        store = .init(place: .init(root: root, oldDatabaseFolder: root, oldUploads: root))
        watcher = .init(store: store, processManager: MockProcessManager()) { _, _, _ in Empty().eraseToAnyPublisher() }
        openPage()
    }

    override func tearDown() {
        testee = nil
        interactor = nil
        store = nil
        watcher = nil
        ends = []
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    // MARK: - Who gets it

    func test_send_shouldGoToThisOnePersonInTheClass() throws {
        write()

        send()

        XCTAssertEqual(interactor.sent.count, 1)
        let message = try XCTUnwrap(interactor.sent.first)
        XCTAssertEqual(message.recipientIDs, [testData.guardian])
        XCTAssertEqual(message.context, testData.course)
        XCTAssertEqual(message.subject, testData.courseName)
        XCTAssertEqual(message.body, testData.text)
        XCTAssertEqual(message.conversationID, nil)
        XCTAssertEqual(message.includedMessages, [])
        XCTAssertEqual(message.bulkMessage, false)
    }

    func test_receiver_whenSomethingTriesToChangeIt_shouldStayTheSame() throws {
        write()
        let compose = try XCTUnwrap(testee.field.compose)
        let receivers = testee.field.receivers
        let other = Recipient(id: "31", name: "name 31", avatarURL: nil)
        let conversation = Conversation.make(from: .make(
            id: "1",
            participants: [.make(id: "20"), .make(id: "31")],
            audience: ["20", "31"],
            messages: [.make(author_id: "31", participating_user_ids: ["20", "31"])]
        ), in: databaseClient)

        // WHEN
        compose.setReceivers([other])
        compose.setReceivers([])
        compose.send(to: [other], from: page)
        compose.send(to: compose.recipients + [other], from: page)
        receivers.update(conversation)
        receivers.chooseReply()
        receivers.chooseReplyAll()
        testee.field.compose?.bodyText = ""
        write()
        // THEN
        XCTAssertEqual(interactor.sent, [])
        XCTAssertEqual(compose.recipients.flatMap(\.ids), [testData.guardian])
        XCTAssertEqual(receivers.people.map(\.id), [testData.guardian])

        // WHEN
        send()
        // THEN
        XCTAssertEqual(interactor.sent.map(\.recipientIDs), [[testData.guardian]])
    }

    func test_title_shouldNameTheGuardianAndThePupil() {
        XCTAssertEqual(testee.title, testData.name)
        XCTAssertEqual(testee.subtitle, "Guardian of pupil 1")
    }

    // MARK: - Send

    func test_send_whenTheServerHasIt_shouldGoOnInTheConversation() throws {
        write()

        // WHEN two fast taps
        send()
        send()
        // THEN the text waits in the field
        XCTAssertEqual(interactor.sent.count, 1)
        XCTAssertEqual(testee.field.compose?.isSending, true)
        XCTAssertEqual(testee.field.compose?.bodyText, testData.text)
        XCTAssertEqual(ends, [])

        // WHEN
        interactor.didAnswer?(.make(id: "99"), try XCTUnwrap(interactor.sent.first))
        interactor.answer(nil)
        // THEN
        XCTAssertEqual(ends, [.sent(conversationID: "99")])
        XCTAssertEqual(store.drafts(of: currentSession).count, 0)

        // WHEN the page goes away
        testee = nil
        // THEN
        XCTAssertEqual(store.allDrafts(of: currentSession).count, 0)
        XCTAssertEqual(interactor.sent.count, 1)
    }

    func test_send_whenTheServerRefuses_shouldKeepTheTextAndTheReceiver() {
        write()
        send()

        // WHEN the person is not in the class any more
        interactor.answer(NSError.instructureError("some message", code: HttpError.badRequest))
        // THEN
        XCTAssertEqual(ends, [])
        XCTAssertEqual(testee.field.compose?.isShowingNotSentAlert, true)
        XCTAssertEqual(testee.field.compose?.bodyText, testData.text)

        // WHEN the teacher tries it again
        send()
        // THEN
        XCTAssertEqual(interactor.sent.map(\.recipientIDs), [[testData.guardian], [testData.guardian]])
    }

    func test_send_withoutANetwork_shouldKeepTheTextForTheNextTime() {
        write()
        send()

        interactor.answer(URLError(.cannotConnectToHost))
        XCTAssertEqual(testee.field.compose?.isShowingNotSentAlert, true)
        testee.goBack(from: page)

        XCTAssertEqual(ends, [.closed])
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.notSent])
        openPage()
        XCTAssertEqual(testee.field.compose?.bodyText, testData.text)
        XCTAssertEqual(testee.field.hasContent, true)
    }

    func test_send_withoutAClearAnswer_shouldNotSendItAgainByItself() {
        write()
        send()
        interactor.outcomes = [.notSent]

        // WHEN
        interactor.answer(URLError(.timedOut))
        // THEN
        XCTAssertEqual(testee.field.compose?.isShowingNoAnswerAlert, true)
        XCTAssertEqual(testee.field.compose?.bodyText, testData.text)
        XCTAssertEqual(interactor.sent.count, 1)
        XCTAssertEqual(ends, [])

        // WHEN the teacher wants to wait
        testee.field.compose?.waitButtonDidTap(page)
        // THEN the list of messages has it
        XCTAssertEqual(ends, [.closed])
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.waiting])
        XCTAssertEqual(interactor.sent.count, 1)
    }

    /// With some settings of the school, Canvas says "created" and gives an empty list.
    func test_send_whenTheServerNamesNoConversation_shouldTakeItAsNoClearAnswer() {
        write()
        send()
        interactor.outcomes = [.notSent]

        interactor.answer(nil)

        XCTAssertEqual(ends, [])
        XCTAssertEqual(testee.field.compose?.isShowingNoAnswerAlert, true)
        XCTAssertEqual(testee.field.compose?.bodyText, testData.text)
        XCTAssertEqual(interactor.sent.count, 1)
    }

    func test_send_whenTheServerNamesNoConversationAfterThePage_shouldKeepTheTextInTheListOfMessages() {
        write()
        send()
        testee.goBack(from: page)

        interactor.answer(nil)
        drainMainQueue()

        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.waiting])
        XCTAssertEqual(store.drafts(of: currentSession).first?.content.text, testData.text)
    }

    // MARK: - Back

    func test_goBack_whenNothingIsWritten_shouldLeaveNoDraft() {
        testee.goBack(from: page)

        XCTAssertEqual(ends, [.closed])
        XCTAssertEqual(store.allDrafts(of: currentSession).count, 0)
    }

    func test_goBack_shouldKeepTheTextForThisGuardianInThisClass() throws {
        write()

        testee.goBack(from: page)

        XCTAssertEqual(ends, [.closed])
        XCTAssertEqual(interactor.sent, [])
        let draft = try XCTUnwrap(store.drafts(of: currentSession).first)
        XCTAssertEqual(draft.state, .draft)
        XCTAssertEqual(draft.disabledFields.recipientsDisabled, true)
        XCTAssertEqual(store.firstMessage(to: makeGuardian(), of: currentSession)?.id, draft.id)
        // A brother or sister in the class has the same conversation
        XCTAssertEqual(store.firstMessage(to: makeGuardian(pupilID: "21"), of: currentSession)?.id, draft.id)
        XCTAssertEqual(store.firstMessage(to: makeGuardian(id: "31"), of: currentSession)?.id, nil)
        XCTAssertEqual(store.firstMessage(to: makeGuardian(course: .course("43")), of: currentSession)?.id, nil)

        // WHEN the page opens again
        openPage()
        send()
        // THEN
        XCTAssertEqual(interactor.sent.map(\.recipientIDs), [[testData.guardian]])
        XCTAssertEqual(interactor.sent.first?.body, testData.text)
    }

    func test_goBack_whileTheMessageIsOnItsWay_shouldLeaveItInTheListOfMessages() {
        write()
        send()

        // WHEN
        testee.goBack(from: page)
        // THEN
        XCTAssertEqual(ends, [.closed])
        XCTAssertEqual(store.drafts(of: currentSession).map(\.state), [.waiting])

        // WHEN
        interactor.didAnswer?(.make(id: "99"), MessageParameters(subject: "", body: "", recipientIDs: [], bulkMessage: false))
        interactor.answer(nil)
        // THEN
        waitUntil(5, shouldFail: true) { store.drafts(of: currentSession).isEmpty }
        XCTAssertEqual(interactor.sent.count, 1)
        XCTAssertEqual(ends, [.closed])
    }

    // MARK: - Page

    func test_makePage_shouldOpenWhatIsThere() {
        // WHEN there is a conversation
        XCTAssertTrue(makePage(conversationID: "1") is CoreHostingController<TalkView>)

        // WHEN there is none
        XCTAssertTrue(makePage(conversationID: nil) is CoreHostingController<NewTalkView>)

        // WHEN there is a draft, and a conversation since then
        write()
        testee.goBack(from: page)
        // THEN its text goes there
        XCTAssertTrue(makePage(conversationID: "1") is CoreHostingController<TalkView>)
        // It is not gone before the field has it
        XCTAssertEqual(store.drafts(of: currentSession).count, 1)

        // WHEN a message to this guardian is perhaps there
        openPage()
        send()
        testee.goBack(from: page)
        // THEN no empty field invites to write it again
        XCTAssertTrue(makePage(conversationID: nil) is CoreHostingController<ComposeMessageView>)
    }

    func test_makePage_whenAMessageIsPerhapsThereAndAnOlderConversationToo_shouldOpenTheMessage() {
        write()
        send()
        testee.goBack(from: page)

        XCTAssertTrue(makePage(conversationID: "1") is CoreHostingController<ComposeMessageView>)
    }

    func test_makePage_whenTheDraftHasAFile_shouldOpenTheDraft() throws {
        write()
        testee.goBack(from: page)
        var draft = try XCTUnwrap(store.drafts(of: currentSession).first)
        draft.attachments = [.init(name: "some name.pdf", size: 42, mimeClass: nil, contentType: nil, id: "8", isFromCanvas: false)]
        try store.save(draft, of: currentSession)

        XCTAssertTrue(makePage(conversationID: "1") is CoreHostingController<NewTalkView>)
    }

    // MARK: - Private helpers

    private func openPage() {
        testee = nil
        ends = []
        let guardian = makeGuardian()
        interactor = .init()
        let field = TalkFieldViewModel(
            receivers: TalkReceivers(
                myID: currentSession.userID,
                reader: .teacher,
                interactor: NobodyAsksForFamilies(),
                isBusy: { false },
                scheduler: .immediate
            ),
            lastDraft: { _ in nil },
            makeCompose: { [unowned self] in makeCompose($0) },
            didSend: {}
        )
        testee = NewTalkViewModel(
            talk: .init(guardian: guardian, name: testData.name, courseName: testData.courseName, conversationID: nil),
            draft: store.firstMessage(to: guardian, of: currentSession),
            field: field
        )
        testee.didEnd = { [weak self] in self?.ends.append($0) }
    }

    private func makePage(conversationID: String?) -> UIViewController {
        GuardianTalkAssembly.makePage(
            .init(guardian: makeGuardian(), name: testData.name, courseName: testData.courseName, conversationID: conversationID),
            env: environment,
            store: store
        )
    }

    private func makeGuardian(id: String? = nil, pupilID: String = "20", course: Context? = nil) -> GuardianOfPupil {
        .init(id: id ?? testData.guardian, contactName: testData.name, pupilID: pupilID, pupilName: "pupil 1", course: course ?? testData.course)
    }

    private func write() {
        testee.field.compose?.bodyText = testData.text
    }

    /// As the page does it: the button gives back the line with which it was drawn.
    private func send() {
        let line = TalkLine(of: testee.field.receivers)
        testee.field.receivers.didShow(line)
        testee.field.send(line, from: page)
    }

    private func makeCompose(_ options: ComposeMessageOptions) -> ComposeMessageViewModel {
        ComposeMessageViewModel(
            options: options,
            interactor: interactor,
            scheduler: .immediate,
            recipientInteractor: RecipientInteractorMock(),
            inboxSettingsInteractor: InboxSettingsInteractorPreview(),
            studentAccessInteractor: StudentAccessInteractorMock(),
            env: environment,
            draftStore: store,
            draftWatcher: watcher,
            familyInteractor: NobodyAsksForFamilies(),
            playSuccess: {}
        )
    }
}

/// The receiver is a guardian already. An answer could only bring somebody else into the message.
private struct NobodyAsksForFamilies: FamilyInteractor {

    func receivers(for recipients: [Recipient], in context: Context) -> AnyPublisher<FamilyReceivers, Error> {
        XCTFail("Nobody comes along")
        return Empty().eraseToAnyPublisher()
    }

    func guardianIDs(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Set<String>], Error> {
        XCTFail("Nobody comes along")
        return Empty().eraseToAnyPublisher()
    }

    func logins(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Bool], Error> {
        XCTFail("There is no pupil in it")
        return Empty().eraseToAnyPublisher()
    }
}

private final class MessageInteractorStub: ComposeMessageInteractor {
    let attachments = CurrentValueSubject<[File], Never>([])
    let didUploadFiles = PassthroughSubject<Result<Void, Error>, Never>()
    var didAnswer: ((APIConversation, MessageParameters) -> Void)?
    private(set) var sent: [MessageParameters] = []
    private var promise: ((Result<URLResponse?, Error>) -> Void)?

    /// - parameters:
    ///   - error: Nil if the server has taken the message.
    func answer(_ error: Error?) {
        promise?(error.map { .failure($0) } ?? .success(nil))
    }

    func createConversation(parameters: MessageParameters) -> Future<URLResponse?, Error> {
        sent.append(parameters)
        return Future { self.promise = $0 }
    }

    func addConversationMessage(parameters: MessageParameters) -> Future<URLResponse?, Error> {
        XCTFail("There is no conversation yet")
        return Future { $0(.success(nil)) }
    }

    var outcomes: [SendAttempt.Outcome] = []
    func outcomes(of attempts: [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error> {
        Just(outcomes).setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    func restore(_ attachment: MessageDraft.Attachment, copy: URL?) -> File? { nil }
    func deletedFiles(among files: [File]) -> AnyPublisher<(files: [File], isComplete: Bool), Never> { Empty().eraseToAnyPublisher() }
    func replaceDeleted(file: File, copy: URL?) -> File? { nil }
    func isFromCanvas(_ file: File) -> Bool { false }
    func release() {}
    func cancel() {}
    func addFile(url: URL) -> File? { nil }
    func addFile(file: File) {}
    func retry(file: File, copy: URL?) {}
    func removeFile(file: File) {}
}
