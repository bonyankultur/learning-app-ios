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

/// The numbers are those of the cases that the second reader has written down for the conversation page.
final class TalkReceiversTests: CoreTestCase {

    private static let testData = (
        me: "7",
        teacher: "10",
        teacher2: "11",
        pupil: "20",
        pupil2: "21",
        guardian: "30",
        guardian2: "31",
        now: Date.make(year: 2025, month: 9, day: 15, hour: 12)
    )
    private lazy var testData = Self.testData

    private typealias Written = (by: String, to: [String])

    private let family = ["20": "StudentEnrollment", "30": "ObserverEnrollment", "31": "ObserverEnrollment"]
    private let twoFamilies = ["10": "TeacherEnrollment", "20": "StudentEnrollment", "21": "StudentEnrollment", "30": "ObserverEnrollment", "31": "ObserverEnrollment"]

    private var testee: TalkReceivers!
    private var interactor: GuardiansMock!
    private var lastID = 100

    override func setUp() {
        super.setUp()
        Clock.mockNow(testData.now)
        interactor = .init()
        testee = makeReceivers()
    }

    override func tearDown() {
        testee = nil
        interactor = nil
        Clock.reset()
        super.tearDown()
    }

    // MARK: - The rule

    func test_case7_newestMessageOfAnother_shouldBeTheFamily() {
        interactor.guardians = ["20": ["30", "31"]]
        show(family, [(by: "20", to: ["7", "30", "31"]), (by: "7", to: ["20", "30", "31"])])

        XCTAssertEqual(testee.receiverIDs, ["20", "30", "31"])
        XCTAssertEqual(testee.families, .one)
        XCTAssertEqual(testee.isStrong, false)
        XCTAssertEqual(testee.canSend, true)
    }

    func test_case7_and12_ownNewestMessageToOnePerson_shouldKeepThisPerson() {
        interactor.guardians = ["20": ["30", "31"]]
        let earlier: [Written] = [(by: "20", to: ["7", "30", "31"])]

        // WHEN "only to the guardian 30"
        show(family, [(by: "7", to: ["30"])] + earlier)
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["30"])
        XCTAssertEqual(testee.isStrong, false)

        // WHEN somebody else writes
        show(family, [(by: "31", to: ["7", "20", "30"]), (by: "7", to: ["30"])] + earlier)
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["20", "30", "31"])
    }

    func test_case8_ownNewestMessageToSeveralFamilies_shouldCountOnce() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]

        // WHEN the guardian 30 has written before
        show(twoFamilies, [(by: "7", to: ["10", "20", "21", "30", "31"]), (by: "30", to: ["7", "10", "20", "21", "31"])])
        // THEN the next answer goes to the writer, and the line stands out
        XCTAssertEqual(testee.receiverIDs, ["30"])
        XCTAssertEqual(testee.isStrong, true)
        testee.didWrite(hasContent: true)
        XCTAssertEqual(testee.isStrong, false)

        // WHEN nobody has answered yet (case 14)
        testee = makeReceivers()
        show(twoFamilies, [(by: "7", to: ["20", "21", "30", "31"])])
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["20", "21", "30", "31"])
        XCTAssertEqual(testee.families, .several(2))
    }

    func test_case7_notesOfCanvas_shouldNotDecide() {
        interactor.guardians = ["20": ["30", "31"]]

        show(family, [(by: "7", to: ["30"]), (by: "20", to: ["7", "30", "31"])], noteBy: "31")

        XCTAssertEqual(testee.receiverIDs, ["30"])
    }

    func test_case19_theListAfterAnOwnMessage_shouldBeTheSameWhenThePageOpensAgain() {
        interactor.guardians = ["20": ["30", "31"]]
        let earlier: [Written] = [(by: "20", to: ["7", "30", "31"])]
        let conversation = makeConversation(family, earlier)
        testee.update(conversation)
        Clock.mockNow(testData.now.addingTimeInterval(600))
        testee.didWrite(hasContent: true)
        testee.didSend()
        let receiverIDs = testee.receiverIDs
        XCTAssertEqual(receiverIDs, ["20", "30", "31"])

        // WHEN the server does not have it yet, has it, and the page opens again
        testee.update(conversation)
        XCTAssertEqual(testee.receiverIDs, receiverIDs)
        show(family, [(by: "7", to: receiverIDs)] + earlier)
        XCTAssertEqual(testee.receiverIDs, receiverIDs)
        testee = makeReceivers()
        show(family, [(by: "7", to: receiverIDs)] + earlier)
        // THEN
        XCTAssertEqual(testee.receiverIDs, receiverIDs)
    }

    func test_case18_shouldBeThePeopleOfReplyOnThePageOfToday() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]
        let everybody = { (people: [String: String?], writer: String) in people.keys.filter { $0 != writer } + ["7"] }

        for people in [family, twoFamilies, ["20": "StudentEnrollment", "10": "TeacherEnrollment"]] {
            for writer in people.keys.sorted() {
                for to in [everybody(people, writer), ["7"]] {
                    testee = makeReceivers()
                    let conversation = show(people, [(by: writer, to: to)])
                    let options = ComposeMessageOptions(fromType: .reply(conversation: conversation), reader: .teacher)
                    let confirmed = options.familyAnswer?.guardiansToCheck.map(\.id).filter { interactor.guardians?["20"]?.contains($0) == true } ?? []

                    let expected = options.fieldContents.selectedRecipients.flatMap(\.ids) + confirmed
                    XCTAssertEqual(testee.receiverIDs, Set(expected).sorted(), "\(writer) to \(to)")
                }
            }
        }
    }

    // MARK: - Nobody

    func test_case2_and4_whenTheWriterHasLeft_shouldBeNobodyAndNeverAll() {
        interactor.guardians = ["20": ["30"]]

        show(["20": "StudentEnrollment", "30": "ObserverEnrollment"], [(by: "31", to: ["7", "20", "30"])])

        XCTAssertEqual(testee.receiverIDs, [])
        XCTAssertEqual(testee.canSend, false)
        // The person chooses
        testee.chooseReplyAll()
        XCTAssertEqual(testee.receiverIDs, ["20", "30"])
        XCTAssertEqual(testee.canSend, true)
    }

    func test_case4_aPersonWithoutARecord_shouldGetNothing() {
        interactor.guardians = ["20": ["30"]]

        show(["20": "StudentEnrollment", "30": "ObserverEnrollment"], [(by: "7", to: ["30", "99"])], withoutRecord: ["99"])
        XCTAssertEqual(testee.receiverIDs, ["30"])

        testee.chooseReplyAll()
        XCTAssertEqual(testee.receiverIDs, ["20", "30"])
    }

    func test_case2_beforeTheConversationIsThere_shouldBeNobody() {
        XCTAssertEqual(testee.receiverIDs, [])
        XCTAssertEqual(testee.canSend, false)

        // WHEN the person has written before the messages come
        testee.didWrite(hasContent: true)
        interactor.guardians = ["20": ["30", "31"]]
        show(family, [(by: "20", to: ["7", "30", "31"])])
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["20", "30", "31"])
        XCTAssertEqual(testee.canSend, true)
    }

    // MARK: - Guardians are found

    /// The guardian 30 has written, and the app of the guardian has left 31 out.
    private var withoutTheOtherGuardian: [Written] { [(by: "30", to: ["7", "20"])] }

    func test_case5_beforeTheFirstLetter_shouldChangeTheListWithoutASign() {
        show(family, withoutTheOtherGuardian)
        XCTAssertEqual(testee.receiverIDs, ["20", "30"])
        XCTAssertEqual(testee.question, .asking)
        XCTAssertEqual(testee.canSend, false)

        interactor.answer(["20": ["30", "31"]])

        XCTAssertEqual(testee.receiverIDs, ["20", "30", "31"])
        XCTAssertEqual(testee.newIDs, [])
        XCTAssertEqual(testee.leftOut, [])
        XCTAssertEqual(testee.canSend, true)
    }

    func test_case5_afterTheFirstLetter_shouldWaitUntilTheLineShowsThem() {
        show(family, withoutTheOtherGuardian)
        testee.didWrite(hasContent: true)

        // WHEN
        interactor.answer(["20": ["30", "31"]])
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["20", "30", "31"])
        XCTAssertEqual(testee.newIDs, ["31"])
        XCTAssertEqual(testee.canSend, false)

        // WHEN the line stands there
        testee.didShow(["20", "30", "31"])
        // THEN
        XCTAssertEqual(testee.canSend, true)
    }

    func test_case5_whenThereIsNoNetwork_shouldWaitAndAskAgain() {
        for error in [URLError(.notConnectedToInternet) as Error, APIError.unauthorized(localizedMessage: "some message")] {
            testee = makeReceivers()
            show(family, withoutTheOtherGuardian)

            // WHEN
            interactor.answer(error)
            // THEN
            XCTAssertEqual(testee.question, .failed)
            XCTAssertEqual(testee.receiverIDs, ["20", "30"])
            XCTAssertEqual(testee.canSend, false)

            // WHEN
            testee.askAgain()
            XCTAssertEqual(testee.question, .asking)
            interactor.answer(["20": ["30", "31"]])
            // THEN
            XCTAssertEqual(testee.receiverIDs, ["20", "30", "31"])
            XCTAssertEqual(testee.canSend, true)
        }
    }

    func test_case5_whenCanvasRefuses_shouldLeaveThemOutAndSayIt() {
        show(family, withoutTheOtherGuardian)

        interactor.answer(NSError.instructureError("some message", code: HttpError.forbidden))

        XCTAssertEqual(testee.question, .refused)
        XCTAssertEqual(testee.receiverIDs, ["20", "30"])
        XCTAssertEqual(testee.leftOut.map(\.id), ["31"])
        XCTAssertEqual(testee.canSend, true)
    }

    func test_case5_whenThereIsNothingToAsk_shouldNotWait() {
        show(["20": "StudentEnrollment", "10": "TeacherEnrollment"], [(by: "20", to: ["7", "10"])])

        XCTAssertEqual(testee.question, .none)
        XCTAssertEqual(interactor.askCount, 0)
        XCTAssertEqual(testee.canSend, true)
    }

    func test_case16_aGuardianOfAnotherFamily_shouldStayOutAndTheLineSaysIt() {
        interactor.guardians = ["20": ["30"]]

        show(family, withoutTheOtherGuardian)

        XCTAssertEqual(testee.receiverIDs, ["20", "30"])
        XCTAssertEqual(testee.leftOut.map(\.id), ["31"])
    }

    func test_case16_aGuardian_shouldHearWhoDoesNotGetIt() {
        testee = makeReceivers(reader: .parent)

        show(["10": "TeacherEnrollment", "20": "StudentEnrollment", "31": nil], [(by: "10", to: ["7", "20", "31"])])

        XCTAssertEqual(testee.receiverIDs, ["10", "20"])
        XCTAssertEqual(testee.leftOut.map(\.id), ["31"])
        XCTAssertEqual(testee.families, .one)
        XCTAssertEqual(interactor.askCount, 0)
    }

    // MARK: - A new message

    func test_case6_aNewMessage_shouldChangeTheListOnlyBeforeTheFirstLetter() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]
        let first: [Written] = [(by: "30", to: ["7", "10", "20", "21", "31"])]
        let second: [Written] = [(by: "31", to: ["7", "10", "20", "21", "30"])] + first
        show(twoFamilies, first)
        XCTAssertEqual(testee.receiverIDs, ["30"])

        // WHEN
        show(twoFamilies, second)
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["31"])

        // WHEN the teacher writes to 31, and 30 writes again
        testee.didWrite(hasContent: true)
        show(twoFamilies, first + second)
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["31"])
        XCTAssertEqual(testee.newIDs, [])

        // WHEN all of the text is taken away
        testee.didWrite(hasContent: false)
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["30"])
    }

    // MARK: - "Reply" and "Reply All"

    func test_case8_theChoiceOfThePerson_shouldCountForOneMessage() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]
        show(twoFamilies, [(by: "30", to: ["7", "10", "20", "21", "31"])])
        testee.didWrite(hasContent: true)

        // WHEN
        testee.chooseReplyAll()
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["10", "20", "21", "30", "31"])
        XCTAssertEqual(testee.families, .several(2))

        // WHEN
        testee.chooseReply()
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["30"])
        XCTAssertEqual(testee.families, .one)

        // WHEN one goes to all
        testee.chooseReplyAll()
        Clock.mockNow(testData.now.addingTimeInterval(600))
        testee.didSend()
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["30"])
        XCTAssertEqual(testee.isStrong, true)
    }

    // MARK: - Drafts

    func test_case9_and10_aDraft_shouldKeepItsPeopleAsFarAsTheyAreThere() {
        interactor.guardians = ["20": ["30", "31"]]

        // WHEN all of them are there. It opens before the conversation has loaded.
        testee.openDraft(receiverIDs: ["30"])
        show(family, [(by: "20", to: ["7", "30", "31"])])
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["30"])
        XCTAssertEqual(testee.isStrong, false)
        XCTAssertEqual(testee.canSend, true)

        // WHEN 99 has left
        testee.openDraft(receiverIDs: ["30", "99"])
        // THEN nobody comes in their place
        XCTAssertEqual(testee.receiverIDs, ["30"])
        XCTAssertEqual(testee.isStrong, true)
        testee.didWrite(hasContent: true)
        XCTAssertEqual(testee.isStrong, false)

        // WHEN nobody is left
        testee.openDraft(receiverIDs: ["99"])
        // THEN
        XCTAssertEqual(testee.receiverIDs, [])
        XCTAssertEqual(testee.canSend, false)
    }

    func test_case11_anAnswerOnItsWay_shouldCountAsTheNewestMessage() {
        interactor.guardians = ["20": ["30", "31"]]
        let written: [Written] = [(by: "20", to: ["7", "30", "31"])]

        // WHEN it can still arrive
        show(family, written, answerTo: ["30"], isSent: true)
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["30"])

        // WHEN it did not go out
        testee = makeReceivers()
        show(family, written, answerTo: ["30"], isSent: false)
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["20", "30", "31"])
    }

    // MARK: - Kinds of conversation

    func test_case14_brothersAndSisters_shouldBeOneFamilyOnlyWhenCanvasSaysIt() {
        let people = ["20": "StudentEnrollment", "21": "StudentEnrollment", "30": "ObserverEnrollment"]
        show(people, [(by: "7", to: ["20", "21", "30"]), (by: "30", to: ["7", "20", "21"])])
        XCTAssertEqual(testee.canSend, false)

        // WHEN
        interactor.answer(["20": ["30"], "21": ["30"]])
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["20", "21", "30"])
        XCTAssertEqual(testee.families, .one)

        // WHEN they have different guardians
        testee = makeReceivers()
        show(people, [(by: "7", to: ["20", "21", "30"]), (by: "30", to: ["7", "20", "21"])])
        interactor.answer(["20": ["30"], "21": []])
        // THEN
        XCTAssertEqual(testee.receiverIDs, ["30"])
    }

    func test_case14_aTeacherWhoIsAGuardianToo_shouldNotCountAsOnlyATeacher() {
        interactor.guardians = ["20": ["30"]]
        let conversation = makeConversation(["20": "StudentEnrollment", "10": "TeacherEnrollment"], [(by: "20", to: ["7", "10"])])
        let person = conversation.participants.first { $0.id == "10" }
        let role: CommonCourse = databaseClient.insert()
        role.courseID = "42"
        role.role = "ObserverEnrollment"
        person?.commonCourses.insert(role)

        testee.update(conversation)
        testee.chooseReplyAll()

        XCTAssertEqual(testee.people.map(\.isOnlyTeacher), [false, false])
    }

    func test_case14_whenTheConversationHasNoClass_shouldAskNothing() {
        show(["20": "StudentEnrollment", "30": "ObserverEnrollment"], [(by: "30", to: ["7", "20"])], context: nil)

        XCTAssertEqual(testee.receiverIDs, ["30"])
        XCTAssertEqual(interactor.askCount, 0)
        XCTAssertEqual(testee.canSend, true)
    }

    func test_families_ofAPupilOrAGuardian_shouldHaveNoNumber() {
        for reader in [AppEnvironment.App.student, .parent] {
            testee = makeReceivers(reader: reader)
            show(twoFamilies, [(by: "10", to: ["7", "20", "21", "30", "31"])])

            testee.chooseReplyAll()

            XCTAssertEqual(testee.families, .notKnown)
            XCTAssertEqual(testee.canSend, true)
        }
    }

    // MARK: - From 13 years

    func test_case15_and20_aPupilAlone_shouldGetNoGuardian() {
        interactor.guardians = ["20": ["30"]]

        show(["20": "StudentEnrollment"], [(by: "20", to: ["7"])])
        testee.chooseReplyAll()

        XCTAssertEqual(testee.receiverIDs, ["20"])
        XCTAssertEqual(testee.leftOut, [])
        XCTAssertEqual(interactor.askCount, 0)
    }

    func test_case21_and23_aConversationOfTheFamily_shouldKeepItsPeople() {
        interactor.guardians = ["20": ["30", "31"]]

        show(family, [(by: "7", to: ["20", "30", "31"])])

        XCTAssertEqual(testee.receiverIDs, ["20", "30", "31"])
    }

    func test_case22_twoConversationsOfTheSamePupil_shouldNotMix() {
        interactor.guardians = ["20": ["30", "31"]]
        show(family, [(by: "20", to: ["7", "30", "31"])], id: "1")
        let alone = makeReceivers()

        alone.update(makeConversation(["20": "StudentEnrollment"], [(by: "20", to: ["7"])], id: "2"))

        XCTAssertEqual(alone.receiverIDs, ["20"])
        XCTAssertEqual(testee.receiverIDs, ["20", "30", "31"])
    }

    // MARK: - Private helpers

    private func makeReceivers(reader: AppEnvironment.App = .teacher) -> TalkReceivers {
        .init(myID: testData.me, reader: reader, interactor: interactor, scheduler: .immediate)
    }

    /// - parameters:
    ///   - written: The newest one first.
    ///   - isSent: False if the answer did not go out.
    @discardableResult
    private func show(
        _ people: [String: String?],
        _ written: [Written],
        noteBy: String? = nil,
        withoutRecord: [String] = [],
        context: String? = "course_42",
        id: String = "1",
        answerTo: [String]? = nil,
        isSent: Bool = true
    ) -> Conversation {
        let conversation = makeConversation(people, written, noteBy: noteBy, withoutRecord: withoutRecord, context: context, id: id)
        testee.update(conversation, answers: answerTo.map { [makeAnswer(to: $0, isSent: isSent, conversationID: id)] } ?? [])
        return conversation
    }

    private func makeConversation(
        _ people: [String: String?],
        _ written: [Written],
        noteBy: String? = nil,
        withoutRecord: [String] = [],
        context: String? = "course_42",
        id: String = "1"
    ) -> Conversation {
        let ids = people.keys.sorted()
        let note = noteBy.map { [APIConversationMessage.make(id: "note", created_at: Clock.now.addingTimeInterval(1), author_id: $0, generated: true)] } ?? []
        // Each case has messages of its own: the same ID would change those of an earlier conversation.
        let messages = written.enumerated().map { index, message in
            APIConversationMessage.make(
                id: "\(makeID())",
                created_at: Clock.now.addingTimeInterval(-3600 * Double(index)),
                author_id: message.by,
                participating_user_ids: (message.to + [message.by]).map { ID($0) }
            )
        }
        return Conversation.make(from: .make(
            id: id,
            participants: ids.map { id in
                .make(id: id, common_courses: (people[id] ?? nil).map { ["42": [$0]] } ?? [:])
            } + [.make(id: testData.me, common_courses: [:])],
            audience: ids + withoutRecord,
            context_code: context,
            messages: note + messages
        ))
    }

    private func makeID() -> Int {
        lastID += 1
        return lastID
    }

    private func makeAnswer(to receiverIDs: [String], isSent: Bool, conversationID: String) -> AnswerOnItsWay {
        let recipients = receiverIDs.map { Recipient(id: $0, name: "name \($0)", avatarURL: nil) }
        var draft = MessageDraft.make(session: currentSession, kind: .reply, conversationID: conversationID, content: .init(recipients: recipients, text: "some text"))
        draft.isSendFailed = true
        if isSent {
            let parameters = MessageParameters(
                subject: "", body: "some text", recipientIDs: receiverIDs, attachmentIDs: [], context: nil, conversationID: conversationID,
                bulkMessage: false, includedMessages: nil
            )
            draft.attempts = [SendAttempt(parameters: parameters, isAnswer: true, startedAt: Clock.now.addingTimeInterval(1))]
            draft.lastSentAt = Clock.now
            draft.sentContent = draft.content
        }
        return AnswerOnItsWay(draft: draft, conversationID: conversationID)!
    }
}

private final class GuardiansMock: FamilyInteractor {
    /// Nil if the server has not answered yet.
    var guardians: [String: Set<String>]?
    private(set) var askCount = 0
    private var answers = PassthroughSubject<[String: Set<String>], Error>()

    func answer(_ guardians: [String: Set<String>]) { answers.send(guardians) }
    func answer(_ error: Error) { answers.send(completion: .failure(error)) }

    func receivers(for recipients: [Recipient], in context: Context) -> AnyPublisher<FamilyReceivers, Error> {
        Empty().eraseToAnyPublisher()
    }

    func guardianIDs(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Set<String>], Error> {
        askCount += 1
        if let guardians { return Just(guardians).setFailureType(to: Error.self).eraseToAnyPublisher() }
        answers = .init()
        return answers.eraseToAnyPublisher()
    }
}
