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

final class TalkViewModelTests: CoreTestCase {

    private static let testData = (
        me: "7",
        pupil: "Pupil1 Name1",
        guardian: "Guardian1 Name1",
        pupil2: "Pupil2 Name2",
        teacher: "Teacher1 Name3",
        course: "some course",
        now: Date.make(year: 2025, month: 9, day: 15, hour: 12)
    )
    private lazy var testData = Self.testData

    private var testee: TalkViewModel!
    private var details: MessageDetailsInteractorStub!
    private var interactor: FamilyInteractorStub!
    private let watcher = MessageDraftWatcher { _, _, _ in Empty().eraseToAnyPublisher() }

    override func setUp() {
        super.setUp()
        Clock.mockNow(testData.now)
        details = .init()
        interactor = .init()
        testee = makeViewModel(reader: .teacher)
    }

    override func tearDown() {
        testee = nil
        details = nil
        interactor = nil
        Clock.reset()
        super.tearDown()
    }

    // MARK: - Messages

    func test_days_shouldHaveTheOldestMessageFirst() {
        XCTAssertEqual(testee.days, [])

        show([pupil], messages: [
            .make(id: "2", created_at: testData.now, author_id: testData.me, participating_user_ids: ["7", "20"]),
            .make(id: "1", created_at: testData.now.addingTimeInterval(-60), body: "some text", author_id: "20", participating_user_ids: ["7", "20"])
        ])

        XCTAssertEqual(testee.days.flatMap(\.bubbles).map(\.id), ["1", "2"])
        XCTAssertEqual(testee.days.flatMap(\.bubbles).map(\.isOwn), [false, true])
        XCTAssertEqual(testee.messages["1"]?.body, "some text")
        XCTAssertEqual(testee.receivers.people.map(\.id), ["20"])
    }

    func test_onlyToText_shouldNameThoseWhoGotIt() throws {
        interactor.guardians = ["20": ["30"]]
        show([pupil, guardian], messages: [
            .make(id: "1", created_at: testData.now, author_id: testData.me, participating_user_ids: ["7", "30"])
        ])
        let bubble = try XCTUnwrap(testee.days.first?.bubbles.first)
        XCTAssertEqual(testee.onlyToText(bubble), "Only to Guardian1")

        show([pupil, guardian], messages: [
            .make(id: "2", created_at: testData.now, author_id: testData.me, participating_user_ids: ["7", "20", "30"])
        ])
        XCTAssertEqual(try testee.onlyToText(XCTUnwrap(testee.days.first?.bubbles.first)), nil)
    }

    func test_onlyToText_ofAMessageToTheReader_shouldSayYou() throws {
        interactor.guardians = ["20": ["30"]]
        show([pupil, guardian, teacher], messages: [
            .make(id: "1", created_at: testData.now, author_id: "20", participating_user_ids: ["7", "20"])
        ])
        XCTAssertEqual(try testee.onlyToText(XCTUnwrap(testee.days.first?.bubbles.first)), "Only to you")

        show([pupil, guardian, teacher], messages: [
            .make(id: "2", created_at: testData.now, author_id: "20", participating_user_ids: ["30", "7", "20"])
        ])
        let names = ListFormatter.localizedString(from: ["you", "Guardian1"])
        XCTAssertEqual(try testee.onlyToText(XCTUnwrap(testee.days.first?.bubbles.first)), "Only to \(names)")
    }

    func test_name_ofSomebodyWhoHasLeft_shouldStillBeThere() {
        show([pupil, guardian], audience: ["20"])

        XCTAssertEqual(testee.name(ofID: "20"), "Pupil1")
        XCTAssertEqual(testee.name(ofID: "30"), testData.guardian)
        XCTAssertEqual(testee.name(ofID: "99"), "")
    }

    // MARK: - Title

    func test_hasTitle_shouldBeFalseUntilTheConversationIsThere() {
        XCTAssertEqual(testee.hasTitle, false)

        show([pupil])

        XCTAssertEqual(testee.hasTitle, true)
    }

    func test_title_ofOnePerson_shouldBeTheWholeNameWithTheRole() {
        for (person, role) in [(pupil, "Pupil"), (guardian, "Guardian"), (teacher, "Teacher")] {
            testee = makeViewModel(reader: .teacher)
            show([person])

            XCTAssertEqual(testee.title, person.name)
            XCTAssertEqual(testee.subtitle, role + " · " + testData.course)
        }
    }

    func test_title_ofOneFamily_shouldBeTheNames() {
        interactor.guardians = ["20": ["30"]]

        show([pupil, guardian])

        XCTAssertEqual(testee.title, ListFormatter.localizedString(from: ["Pupil1", "Guardian1"]))
        XCTAssertEqual(testee.subtitle, testData.course)
        XCTAssertEqual(testee.shorterTitles, ["Pupil1 + 1 more"])
        XCTAssertEqual(testee.shorterSubtitles, [])
    }

    func test_title_ofSeveralFamilies_shouldBeTheNumberOnlyWhenATeacherKnowsIt() {
        let names = ListFormatter.localizedString(from: ["Pupil1", "Guardian1", "Pupil2"])
        interactor.guardians = ["20": ["30"], "21": []]

        show([pupil, guardian, pupil2])
        XCTAssertEqual(testee.title, "2 families")
        XCTAssertEqual(testee.subtitle, names)
        XCTAssertEqual(testee.shorterTitles, [])
        XCTAssertEqual(testee.shorterSubtitles, ["Pupil1, Guardian1 + 1 more", "Pupil1 + 2 more"])

        // WHEN the question fails
        interactor.guardians = nil
        testee = makeViewModel(reader: .teacher)
        show([pupil, guardian, pupil2])
        // THEN
        XCTAssertEqual(testee.title, names)
        XCTAssertEqual(testee.subtitle, testData.course)

        // WHEN somebody else reads it
        testee = makeViewModel(reader: .student)
        show([pupil, guardian, pupil2])
        // THEN
        XCTAssertEqual(testee.title, names)
    }

    // MARK: - Answers on their way

    func test_receiverText_shouldBeThereOnlyIfTheLineHasOthers() throws {
        interactor.guardians = ["20": ["30"]]
        show([pupil, guardian], messages: [.make(id: "1", author_id: "20", participating_user_ids: ["7", "20", "30"])])

        XCTAssertEqual(testee.receiverText(of: try makeAnswer(to: ["20", "30"])), nil)
        XCTAssertEqual(testee.receiverText(of: try makeAnswer(to: ["30"])), "To Guardian1")
        // Somebody who has left
        XCTAssertEqual(testee.receiverText(of: try makeAnswer(to: ["99"])), "To name 99")
    }

    func test_stateText_shouldBeShort() throws {
        XCTAssertEqual(testee.stateText(of: try makeAnswer(to: ["20"])), "Not Sent")
        XCTAssertEqual(testee.stateText(of: try makeAnswer(to: ["20"], sentAt: testData.now)), "Sending")
        XCTAssertEqual(testee.stateText(of: try makeAnswer(to: ["20"], sentAt: testData.now.addingTimeInterval(-3600))), "Perhaps sent")
    }

    // MARK: - On the screen

    func test_isOnScreen_shouldTellTheWatcherWhichConversationItIs() {
        testee.isOnScreen = true
        XCTAssertEqual(watcher.conversationOnScreen, nil)

        // WHEN it loads after the page has appeared
        show([pupil])
        // THEN
        XCTAssertEqual(watcher.conversationOnScreen, "1")

        // WHEN
        testee.isOnScreen = false
        // THEN
        XCTAssertEqual(watcher.conversationOnScreen, nil)
    }

    func test_subtitle_whenThePageLiesOverTheContactsOfAPupil_shouldNameThePupil() {
        let contact = GuardianOfPupil(id: "30", contactName: "Other Name", pupilID: "20", pupilName: testData.pupil, course: .course("42"))
        testee.openedFrom = GuardianTalk(guardian: contact, name: testData.guardian, courseName: testData.course, conversationID: "1")
        show([guardian])
        XCTAssertEqual(testee.accountText, "The account belongs to \(testData.guardian).")
        XCTAssertEqual(testee.title, testData.guardian)
        XCTAssertEqual(testee.subtitle, "Guardian of \(testData.pupil)")

        // WHEN somebody has come into the conversation since
        show([guardian, teacher])
        // THEN
        XCTAssertEqual(testee.subtitle, testData.course)
        XCTAssertEqual(testee.accountText, nil)
    }

    // MARK: - Private helpers

    private typealias Person = (id: String, name: String, role: String)

    private var pupil: Person { ("20", testData.pupil, "StudentEnrollment") }
    private var pupil2: Person { ("21", testData.pupil2, "StudentEnrollment") }
    private var guardian: Person { ("30", testData.guardian, "ObserverEnrollment") }
    private var teacher: Person { ("10", testData.teacher, "TeacherEnrollment") }

    private func makeViewModel(reader: AppEnvironment.App) -> TalkViewModel {
        details = .init()
        let receivers = TalkReceivers(myID: testData.me, reader: reader, interactor: interactor, isBusy: { false }, scheduler: .immediate)
        return TalkViewModel(
            details: MessageDetailsViewModel(
                interactor: details,
                studentAccessInteractor: StudentAccessInteractorMock(),
                myID: testData.me,
                allowArchive: true,
                env: environment
            ),
            receivers: receivers,
            field: TalkFieldViewModel(
                receivers: receivers,
                lastDraft: { _ in nil },
                makeCompose: { [unowned self] in ComposeMessageAssembly.makeViewModel(options: $0, draftStore: MessageDraftStore(), env: environment) },
                didSend: {}
            ),
            myID: testData.me,
            reader: reader,
            draftWatcher: watcher
        )
    }

    /// - parameters:
    ///   - audience: Nil for all of them.
    private func show(_ people: [Person], audience: [String]? = nil, messages: [APIConversationMessage] = [.make(id: "1", author_id: "20")]) {
        let participants = people.map { person in
            APIConversationParticipant.make(id: person.id, name: person.name, common_courses: ["42": [person.role]])
        }
        let conversation = Conversation.make(
            from: .make(
                id: "1",
                participants: participants + [.make(id: testData.me, common_courses: [:])],
                audience: audience ?? people.map(\.id),
                context_name: testData.course,
                context_code: "course_42",
                messages: messages
            ),
            in: databaseClient
        )
        details.conversation.send([conversation])
        details.messages.send(conversation.messages)
    }

    private func makeAnswer(to receiverIDs: [String], sentAt: Date? = nil) throws -> AnswerOnItsWay {
        let recipients = receiverIDs.map { Recipient(id: $0, name: "name \($0)", avatarURL: nil) }
        var draft = MessageDraft.make(session: currentSession, kind: .reply, conversationID: "1", content: .init(recipients: recipients, text: "some text"))
        draft.isSendFailed = true
        if let sentAt {
            let parameters = MessageParameters(
                subject: "", body: "some text", recipientIDs: receiverIDs, attachmentIDs: [], context: nil, conversationID: "1",
                bulkMessage: false, includedMessages: nil
            )
            draft.attempts = [SendAttempt(parameters: parameters, isAnswer: true, startedAt: sentAt)]
            draft.lastSentAt = sentAt
            draft.sentContent = draft.content
        }
        return try XCTUnwrap(AnswerOnItsWay(draft: draft, conversationID: "1"))
    }
}

private final class MessageDetailsInteractorStub: MessageDetailsInteractor {
    let state = CurrentValueSubject<StoreState, Never>(.data)
    let subject = CurrentValueSubject<String, Never>("some subject")
    let messages = CurrentValueSubject<[ConversationMessage], Never>([])
    let conversation = CurrentValueSubject<[Core.Conversation], Never>([])
    let starred = CurrentValueSubject<Bool, Never>(false)
    let userMap: [String: ConversationParticipant] = [:]

    func refresh() -> Future<Void, Never> { Future { $0(.success(())) } }
    func updateStarred(starred: Bool) -> Future<URLResponse?, Error> { makeAnswer() }
    func updateState(messageId: String, state: ConversationWorkflowState) -> Future<URLResponse?, Error> { makeAnswer() }
    func deleteConversation(conversationId: String) -> Future<URLResponse?, Error> { makeAnswer() }
    func deleteConversationMessage(conversationId: String, messageId: String) -> Future<URLResponse?, Error> { makeAnswer() }

    private func makeAnswer() -> Future<URLResponse?, Error> { Future { $0(.success(nil)) } }
}

private final class FamilyInteractorStub: FamilyInteractor {
    /// Nil if the question fails.
    var guardians: [String: Set<String>]? = [:]

    func receivers(for recipients: [Recipient], in context: Context) -> AnyPublisher<FamilyReceivers, Error> {
        Empty().eraseToAnyPublisher()
    }

    func logins(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Bool], Error> {
        Empty().eraseToAnyPublisher()
    }

    func guardianIDs(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Set<String>], Error> {
        guard let guardians else { return Fail(error: URLError(.timedOut)).eraseToAnyPublisher() }
        return Just(guardians).setFailureType(to: Error.self).eraseToAnyPublisher()
    }
}
