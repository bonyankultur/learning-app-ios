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

        XCTAssertEqual(receiverIDs, ["20", "30", "31"])
        XCTAssertEqual(testee.families, .one)
        XCTAssertEqual(testee.isStrong, false)
        XCTAssertEqual(canSend, true)
    }

    func test_case7_and12_ownNewestMessageToOnePerson_shouldKeepThisPerson() {
        interactor.guardians = ["20": ["30", "31"]]
        let earlier: [Written] = [(by: "20", to: ["7", "30", "31"])]

        // WHEN "only to the guardian 30"
        show(family, [(by: "7", to: ["30"])] + earlier)
        // THEN
        XCTAssertEqual(receiverIDs, ["30"])
        XCTAssertEqual(testee.isStrong, false)

        // WHEN somebody else writes
        show(family, [(by: "31", to: ["7", "20", "30"]), (by: "7", to: ["30"])] + earlier)
        // THEN
        XCTAssertEqual(receiverIDs, ["20", "30", "31"])
    }

    func test_case8_ownNewestMessageToSeveralFamilies_shouldCountOnce() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]

        // WHEN the guardian 30 has written before
        show(twoFamilies, [(by: "7", to: ["10", "20", "21", "30", "31"]), (by: "30", to: ["7", "10", "20", "21", "31"])])
        // THEN the next answer goes to the writer, and the line stands out
        XCTAssertEqual(receiverIDs, ["30"])
        XCTAssertEqual(testee.isStrong, true)
        testee.didWrite(hasContent: true)
        XCTAssertEqual(testee.isStrong, false)

        // WHEN nobody has answered yet (case 14)
        testee = makeReceivers()
        show(twoFamilies, [(by: "7", to: ["20", "21", "30", "31"])])
        // THEN
        XCTAssertEqual(receiverIDs, ["20", "21", "30", "31"])
        XCTAssertEqual(testee.families, .several(2))
    }

    func test_case7_notesOfCanvas_shouldNotDecide() {
        interactor.guardians = ["20": ["30", "31"]]

        show(family, [(by: "7", to: ["30"]), (by: "20", to: ["7", "30", "31"])], noteBy: "31")

        XCTAssertEqual(receiverIDs, ["30"])
    }

    func test_case19_theListAfterAnOwnMessage_shouldBeTheSameWhenThePageOpensAgain() {
        interactor.guardians = ["20": ["30", "31"]]
        let earlier: [Written] = [(by: "20", to: ["7", "30", "31"])]
        let conversation = makeConversation(family, earlier)
        testee.update(conversation)
        Clock.mockNow(testData.now.addingTimeInterval(600))
        testee.didWrite(hasContent: true)
        let pressed = press()
        let sentTo = receiverIDs
        XCTAssertEqual(pressed, .goesOut(receiverIDs: sentTo))
        XCTAssertEqual(receiverIDs, ["20", "30", "31"])

        // WHEN the server does not have it yet, has it, and the page opens again
        testee.update(conversation)
        XCTAssertEqual(receiverIDs, sentTo)
        show(family, [(by: "7", to: sentTo)] + earlier)
        XCTAssertEqual(receiverIDs, sentTo)
        testee = makeReceivers()
        show(family, [(by: "7", to: sentTo)] + earlier)
        // THEN
        XCTAssertEqual(receiverIDs, sentTo)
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
                    XCTAssertEqual(receiverIDs, Set(expected).sorted(), "\(writer) to \(to)")
                }
            }
        }
    }

    // MARK: - Nobody

    func test_case2_and4_whenTheWriterHasLeft_shouldBeNobodyAndNeverAll() {
        interactor.guardians = ["20": ["30"]]

        show(["20": "StudentEnrollment", "30": "ObserverEnrollment"], [(by: "31", to: ["7", "20", "30"])])

        XCTAssertEqual(receiverIDs, [])
        XCTAssertEqual(canSend, false)
        // The person chooses
        testee.chooseReplyAll()
        XCTAssertEqual(receiverIDs, ["20", "30"])
        XCTAssertEqual(canSend, true)
    }

    func test_case4_aPersonWithoutARecord_shouldGetNothing() {
        interactor.guardians = ["20": ["30"]]

        show(["20": "StudentEnrollment", "30": "ObserverEnrollment"], [(by: "7", to: ["30", "99"])], withoutRecord: ["99"])
        XCTAssertEqual(receiverIDs, ["30"])

        testee.chooseReplyAll()
        XCTAssertEqual(receiverIDs, ["20", "30"])
    }

    func test_case2_beforeTheConversationIsThere_shouldBeNobody() {
        XCTAssertEqual(receiverIDs, [])
        XCTAssertEqual(canSend, false)

        // WHEN the person has written before the messages come
        testee.didWrite(hasContent: true)
        interactor.guardians = ["20": ["30", "31"]]
        show(family, [(by: "20", to: ["7", "30", "31"])])
        // THEN
        XCTAssertEqual(receiverIDs, ["20", "30", "31"])
        // The line does not show them yet
        XCTAssertEqual(testee.canSend, false)
        XCTAssertEqual(canSend, true)
    }

    // MARK: - Guardians are found

    /// The guardian 30 has written, and the app of the guardian has left 31 out.
    private var withoutTheOtherGuardian: [Written] { [(by: "30", to: ["7", "20"])] }

    func test_case5_beforeTheFirstLetter_shouldChangeTheListWithoutASign() {
        show(family, withoutTheOtherGuardian)
        XCTAssertEqual(receiverIDs, ["20", "30"])
        XCTAssertEqual(testee.question, .asking)
        XCTAssertEqual(canSend, false)

        interactor.answer(["20": ["30", "31"]])

        XCTAssertEqual(receiverIDs, ["20", "30", "31"])
        XCTAssertEqual(testee.newIDs, [])
        XCTAssertEqual(testee.leftOut, [])
        XCTAssertEqual(canSend, true)
    }

    func test_case5_afterTheFirstLetter_shouldWaitUntilTheLineShowsThem() {
        show(family, withoutTheOtherGuardian)
        testee.didWrite(hasContent: true)
        let earlierLine = line
        testee.didShow(earlierLine)

        // WHEN
        interactor.answer(["20": ["30", "31"]])
        // THEN
        XCTAssertEqual(receiverIDs, ["20", "30", "31"])
        XCTAssertEqual(testee.newIDs, ["31"])
        XCTAssertEqual(testee.canSend, false)
        XCTAssertEqual(testee.press(earlierLine, draftID: nil), .stopped)

        // WHEN the line stands there
        testee.didShow(line)
        // THEN
        XCTAssertEqual(testee.canSend, true)
        // The button of the earlier line still sends nothing
        XCTAssertEqual(testee.press(earlierLine, draftID: nil), .stopped)
    }

    func test_case5_whenThereIsNoNetwork_shouldWaitAndAskAgain() {
        for error in [URLError(.notConnectedToInternet) as Error, APIError.unauthorized(localizedMessage: "some message")] {
            testee = makeReceivers()
            show(family, withoutTheOtherGuardian)

            // WHEN
            interactor.answer(error)
            // THEN
            XCTAssertEqual(testee.question, .failed)
            XCTAssertEqual(receiverIDs, ["20", "30"])
            XCTAssertEqual(canSend, false)

            // WHEN
            testee.askAgain()
            XCTAssertEqual(testee.question, .asking)
            interactor.answer(["20": ["30", "31"]])
            // THEN
            XCTAssertEqual(receiverIDs, ["20", "30", "31"])
            XCTAssertEqual(canSend, true)
        }
    }

    func test_case5_whenCanvasRefuses_shouldLeaveThemOutAndSayIt() {
        show(family, withoutTheOtherGuardian)

        interactor.answer(NSError.instructureError("some message", code: HttpError.forbidden))

        XCTAssertEqual(testee.question, .refused)
        XCTAssertEqual(receiverIDs, ["20", "30"])
        XCTAssertEqual(testee.leftOut.map(\.id), ["31"])
        XCTAssertEqual(testee.everybody.map { testee.refusalText(of: $0) != nil }, [false, false, true])
        XCTAssertEqual(canSend, true)
    }

    func test_case5_whenThereIsNothingToAsk_shouldNotWait() {
        show(["20": "StudentEnrollment", "10": "TeacherEnrollment"], [(by: "20", to: ["7", "10"])])

        XCTAssertEqual(testee.question, .none)
        XCTAssertEqual(interactor.askCount, 0)
        XCTAssertEqual(canSend, true)
    }

    func test_case16_aGuardianOfAnotherFamily_shouldStayOutAndTheLineSaysIt() {
        interactor.guardians = ["20": ["30"]]

        show(family, withoutTheOtherGuardian)

        XCTAssertEqual(receiverIDs, ["20", "30"])
        XCTAssertEqual(testee.leftOut.map(\.id), ["31"])
    }

    func test_case16_aGuardian_shouldHearWhoDoesNotGetIt() {
        testee = makeReceivers(reader: .parent)

        show(["10": "TeacherEnrollment", "20": "StudentEnrollment", "31": nil], [(by: "10", to: ["7", "20", "31"])])

        XCTAssertEqual(receiverIDs, ["10", "20"])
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
        XCTAssertEqual(receiverIDs, ["30"])

        // WHEN
        show(twoFamilies, second)
        // THEN
        XCTAssertEqual(receiverIDs, ["31"])

        // WHEN the teacher writes to 31, and 30 writes again
        testee.didWrite(hasContent: true)
        show(twoFamilies, first + second)
        // THEN
        XCTAssertEqual(receiverIDs, ["31"])
        XCTAssertEqual(testee.newIDs, [])

        // WHEN all of the text is taken away
        testee.didWrite(hasContent: false)
        // THEN
        XCTAssertEqual(receiverIDs, ["30"])
    }

    // MARK: - "Reply" and "Reply All"

    func test_case8_theChoiceOfThePerson_shouldCountForOneMessage() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]
        show(twoFamilies, [(by: "30", to: ["7", "10", "20", "21", "31"])])
        testee.didWrite(hasContent: true)

        // WHEN
        testee.chooseReplyAll()
        // THEN
        XCTAssertEqual(receiverIDs, ["10", "20", "21", "30", "31"])
        XCTAssertEqual(testee.families, .several(2))

        // WHEN
        testee.chooseReply()
        // THEN
        XCTAssertEqual(receiverIDs, ["30"])
        XCTAssertEqual(testee.families, .one)

        // WHEN one goes to all
        testee.chooseReplyAll()
        testee.didOpenNames(line, in: "1")
        XCTAssertEqual(press(), .goesOut(receiverIDs: ["10", "20", "21", "30", "31"]))
        // THEN
        XCTAssertEqual(receiverIDs, ["30"])
        XCTAssertEqual(testee.isStrong, true)
    }

    func test_activeAnswer_shouldBeWhatTheListIs() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]
        XCTAssertEqual(testee.activeAnswer, nil)
        show(twoFamilies, [(by: "30", to: ["7", "10", "20", "21", "31"])])
        XCTAssertEqual(testee.activeAnswer, .reply)

        // WHEN the person chooses
        testee.chooseReplyAll()
        XCTAssertEqual(testee.activeAnswer, .replyAll)
        testee.chooseReply()
        XCTAssertEqual(testee.activeAnswer, .reply)

        // WHEN a draft has other people
        testee.openDraft(receiverIDs: ["20"])
        XCTAssertEqual(testee.activeAnswer, nil)

        // WHEN nobody else has written, and the own message went to all
        testee = makeReceivers()
        show(twoFamilies, [(by: "7", to: ["10", "20", "21", "30", "31"])])
        // THEN both are the same people
        XCTAssertEqual(testee.activeAnswer, .reply)
    }

    func test_activeAnswer_whenTheConversationChangesAfterTheChoice_shouldBeNilUntilTheNextPress() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]
        let three = twoFamilies.filter { $0.key != "31" }

        // WHEN somebody new comes after "Reply All"
        show(three, [(by: "30", to: ["7", "10", "20", "21"])])
        testee.chooseReplyAll()
        testee.didWrite(hasContent: true)
        XCTAssertEqual(testee.activeAnswer, .replyAll)
        show(twoFamilies, [(by: "30", to: ["7", "10", "20", "21"])])
        // THEN
        XCTAssertEqual(receiverIDs, ["10", "20", "21", "30"])
        XCTAssertEqual(testee.activeAnswer, nil)

        // WHEN the person presses again
        testee.chooseReplyAll()
        // THEN
        XCTAssertEqual(receiverIDs, ["10", "20", "21", "30", "31"])
        XCTAssertEqual(testee.activeAnswer, .replyAll)

        // WHEN somebody leaves
        show(three, [(by: "30", to: ["7", "10", "20", "21"])])
        // THEN the list is still all of them
        XCTAssertEqual(testee.activeAnswer, .replyAll)

        // WHEN another person writes after "Reply"
        testee = makeReceivers()
        show(twoFamilies, [(by: "30", to: ["7", "10", "20", "21", "31"])])
        testee.chooseReply()
        testee.didWrite(hasContent: true)
        XCTAssertEqual(testee.activeAnswer, .reply)
        show(twoFamilies, [(by: "31", to: ["7", "10", "20", "21", "30"])])
        // THEN
        XCTAssertEqual(receiverIDs, ["30"])
        XCTAssertEqual(testee.activeAnswer, nil)

        // WHEN the person presses again
        testee.chooseReply()
        // THEN
        XCTAssertEqual(receiverIDs, ["31"])
        XCTAssertEqual(testee.activeAnswer, .reply)
    }

    // MARK: - Page of a letter

    func test_check_shouldLeaveTheMessageAsItIs() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]
        show(twoFamilies, [(by: "30", to: ["7", "10", "20", "21", "31"])])
        testee.setReceivers(["20", "21", "30"].map { TalkReceivers.Person(id: $0, name: "name \($0)", part: .unknown, isOnlyTeacher: false) })
        testee.didShow(line)

        XCTAssertEqual(testee.check(line), .readNamesFirst)
        testee.didOpenNames(line, in: "1")
        XCTAssertEqual(testee.check(line), .goesOut(receiverIDs: ["20", "21", "30"]))

        // WHEN the same message goes once more
        testee.didCloseNames(in: "1")
        // THEN the list is still its own
        XCTAssertEqual(receiverIDs, ["20", "21", "30"])
        XCTAssertEqual(testee.check(line), .goesOut(receiverIDs: ["20", "21", "30"]))

        // WHEN the page chooses others
        testee.setReceivers(["20", "21"].map { TalkReceivers.Person(id: $0, name: "name \($0)", part: .unknown, isOnlyTeacher: false) })
        testee.didShow(line)
        // THEN
        XCTAssertEqual(testee.check(line), .readNamesFirst)
    }

    // MARK: - Drafts

    func test_case9_and10_aDraft_shouldKeepItsPeopleAsFarAsTheyAreThere() {
        interactor.guardians = ["20": ["30", "31"]]

        // WHEN all of them are there. It opens before the conversation has loaded.
        testee.openDraft(receiverIDs: ["30"])
        show(family, [(by: "20", to: ["7", "30", "31"])])
        // THEN
        XCTAssertEqual(receiverIDs, ["30"])
        XCTAssertEqual(testee.isStrong, false)
        XCTAssertEqual(canSend, true)

        // WHEN 99 has left
        testee.openDraft(receiverIDs: ["30", "99"])
        // THEN nobody comes in their place
        XCTAssertEqual(receiverIDs, ["30"])
        XCTAssertEqual(testee.isStrong, true)
        // The line stays so until the send
        testee.didWrite(hasContent: true)
        XCTAssertEqual(testee.isStrong, true)
        XCTAssertEqual(press(), .goesOut(receiverIDs: ["30"]))
        XCTAssertEqual(testee.isStrong, false)

        // WHEN nobody is left
        testee.openDraft(receiverIDs: ["99"])
        // THEN
        XCTAssertEqual(receiverIDs, [])
        XCTAssertEqual(canSend, false)
    }

    func test_case11_anAnswerOnItsWay_shouldCountAsTheNewestMessage() {
        interactor.guardians = ["20": ["30", "31"]]
        let written: [Written] = [(by: "20", to: ["7", "30", "31"])]

        // WHEN it can still arrive
        show(family, written, answerTo: ["30"], isSent: true)
        // THEN
        XCTAssertEqual(receiverIDs, ["30"])

        // WHEN it did not go out
        testee = makeReceivers()
        show(family, written, answerTo: ["30"], isSent: false)
        // THEN
        XCTAssertEqual(receiverIDs, ["20", "30", "31"])
    }

    // MARK: - Kinds of conversation

    func test_case14_brothersAndSisters_shouldBeOneFamilyOnlyWhenCanvasSaysIt() {
        let people = ["20": "StudentEnrollment", "21": "StudentEnrollment", "30": "ObserverEnrollment"]
        show(people, [(by: "7", to: ["20", "21", "30"]), (by: "30", to: ["7", "20", "21"])])
        XCTAssertEqual(canSend, false)

        // WHEN
        interactor.answer(["20": ["30"], "21": ["30"]])
        // THEN
        XCTAssertEqual(receiverIDs, ["20", "21", "30"])
        XCTAssertEqual(testee.families, .one)

        // WHEN they have different guardians
        testee = makeReceivers()
        show(people, [(by: "7", to: ["20", "21", "30"]), (by: "30", to: ["7", "20", "21"])])
        interactor.answer(["20": ["30"], "21": []])
        // THEN
        XCTAssertEqual(receiverIDs, ["30"])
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

        XCTAssertEqual(receiverIDs, ["30"])
        XCTAssertEqual(interactor.askCount, 0)
        XCTAssertEqual(canSend, true)
    }

    func test_families_ofAPupilOrAGuardian_shouldHaveNoNumber() {
        for reader in [AppEnvironment.App.student, .parent] {
            testee = makeReceivers(reader: reader)
            show(twoFamilies, [(by: "10", to: ["7", "20", "21", "30", "31"])])

            testee.chooseReplyAll()

            XCTAssertEqual(testee.families, .notKnown)
            XCTAssertEqual(canSend, true)
        }
    }

    // MARK: - From 13 years

    func test_case15_and20_aPupilAlone_shouldGetNoGuardian() {
        interactor.guardians = ["20": ["30"]]

        show(["20": "StudentEnrollment"], [(by: "20", to: ["7"])])
        testee.chooseReplyAll()

        XCTAssertEqual(receiverIDs, ["20"])
        XCTAssertEqual(testee.leftOut, [])
        XCTAssertEqual(interactor.askCount, 0)
    }

    func test_case21_and23_aConversationOfTheFamily_shouldKeepItsPeople() {
        interactor.guardians = ["20": ["30", "31"]]

        show(family, [(by: "7", to: ["20", "30", "31"])])

        XCTAssertEqual(receiverIDs, ["20", "30", "31"])
    }

    func test_case22_twoConversationsOfTheSamePupil_shouldNotMix() {
        interactor.guardians = ["20": ["30", "31"]]
        show(family, [(by: "20", to: ["7", "30", "31"])], id: "1")
        let alone = makeReceivers()

        alone.update(makeConversation(["20": "StudentEnrollment"], [(by: "20", to: ["7"])], id: "2"))

        XCTAssertEqual(alone.people.map(\.id), ["20"])
        XCTAssertEqual(receiverIDs, ["20", "30", "31"])
    }

    // MARK: - The press

    func test_case1_thePress_shouldGiveThePeopleOfThisMessageAndNotOfTheNext() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]
        show(twoFamilies, [(by: "30", to: ["7", "10", "20", "21", "31"])])
        testee.didWrite(hasContent: true)
        testee.chooseReplyAll()

        // WHEN the line shows only numbers
        XCTAssertEqual(press(), .readNamesFirst)
        // THEN the button works, and nothing has gone out
        XCTAssertEqual(canSend, true)
        XCTAssertEqual(receiverIDs, ["10", "20", "21", "30", "31"])

        // WHEN the person has closed the names again
        testee.didOpenNames(line, in: "1")
        testee.didCloseNames(in: "1")
        // THEN
        XCTAssertEqual(press(), .readNamesFirst)

        // WHEN they are open again, and the first list says only now that it has closed
        testee.didOpenNames(line, in: "2")
        testee.didCloseNames(in: "1")
        // THEN
        XCTAssertEqual(press(), .goesOut(receiverIDs: ["10", "20", "21", "30", "31"]))
        XCTAssertEqual(receiverIDs, ["30"])
        // A second press finds an empty field
        XCTAssertEqual(press(), .stopped)
    }

    func test_case1_thePress_whenSomebodyHasLeftSinceTheNamesWereOpen_shouldStop() {
        interactor.guardians = ["20": ["30", "31"]]
        show(family, [(by: "20", to: ["7", "30", "31"])])
        testee.didWrite(hasContent: true)
        let earlierLine = line
        testee.didShow(earlierLine)

        show(["20": "StudentEnrollment", "30": "ObserverEnrollment"], [(by: "20", to: ["7", "30"])])

        XCTAssertEqual(testee.press(earlierLine, draftID: nil), .stopped)
        XCTAssertEqual(testee.isStrong, true)
        XCTAssertEqual(press(), .goesOut(receiverIDs: ["20", "30"]))
    }

    func test_reply_afterReplyAllInOneFamily_shouldLeadBackToThePupilAlone() {
        interactor.guardians = ["20": ["30", "31"]]
        // The pupil has written to the teacher alone, and the teacher has answered all
        let written: [Written] = [(by: "7", to: ["20", "30", "31"]), (by: "20", to: ["7"])]
        show(family, written)
        XCTAssertEqual(receiverIDs, ["20", "30", "31"])

        // WHEN
        testee.chooseReply()
        // THEN
        XCTAssertEqual(receiverIDs, ["20"])
        // It stays after the next answer of the server too
        show(family, written)
        XCTAssertEqual(receiverIDs, ["20"])
        testee.didWrite(hasContent: true)
        XCTAssertEqual(press(), .goesOut(receiverIDs: ["20"]))
        XCTAssertEqual(receiverIDs, ["20"])
    }

    func test_case11_aMessageThatDidNotGoOut_shouldNotDecideTheNextOne() {
        interactor.guardians = ["20": ["30", "31"]]
        // The same messages each time: a new one would end the last message too
        let conversation = makeConversation(family, [(by: "20", to: ["7"])])
        let answer = makeAnswer(to: ["20", "30", "31"], isSent: false, conversationID: "1")
        testee.update(conversation)

        for isInTheDraft in [true, false] {
            testee.chooseReplyAll()
            testee.didWrite(hasContent: true)
            XCTAssertEqual(press(draftID: answer.id), .goesOut(receiverIDs: ["20", "30", "31"]))
            testee.update(conversation)
            XCTAssertEqual(receiverIDs, ["20", "30", "31"])

            // WHEN
            if isInTheDraft { testee.update(conversation, answers: [answer]) } else { testee.didNotGoOut() }
            // THEN
            XCTAssertEqual(receiverIDs, ["20"])
        }
    }

    func test_case11_aMessageThatDidNotGoOut_whileTheNextOneIsWritten_shouldMakeTheLineStrong() {
        interactor.guardians = ["20": ["30", "31"]]
        let written: [Written] = [(by: "20", to: ["7", "30", "31"])]
        let answer = makeAnswer(to: ["20", "30", "31"], isSent: false, conversationID: "1")
        show(family, written)
        testee.didWrite(hasContent: true)
        XCTAssertEqual(press(draftID: answer.id), .goesOut(receiverIDs: ["20", "30", "31"]))

        // WHEN somebody else has written since
        testee.didWrite(hasContent: true)
        let conversation = show(family, [(by: "30", to: ["7", "20", "31"])] + written)
        XCTAssertEqual(testee.isStrong, false)
        testee.update(conversation, answers: [answer])
        // THEN
        XCTAssertEqual(testee.isStrong, true)
        XCTAssertEqual(receiverIDs, ["20", "30", "31"])

        // It says it once, and not for each message after it
        XCTAssertEqual(press(), .goesOut(receiverIDs: ["20", "30", "31"]))
        testee.didWrite(hasContent: true)
        testee.update(conversation, answers: [answer])
        XCTAssertEqual(testee.isStrong, false)
    }

    func test_replyAll_whenTheFieldIsEmptied_shouldBeForgotten() {
        interactor.guardians = ["20": ["30", "31"]]
        show(family, [(by: "20", to: ["7"])])
        testee.chooseReplyAll()
        testee.didWrite(hasContent: true)
        XCTAssertEqual(receiverIDs, ["20", "30", "31"])

        testee.didWrite(hasContent: false)
        testee.didWrite(hasContent: true)

        XCTAssertEqual(receiverIDs, ["20"])
    }

    func test_lastMessage_whenTheClockOfThePhoneIsWrong_shouldStillEndWithTheNextOneOfTheServer() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]
        let first: [Written] = [(by: "30", to: ["7", "10", "20", "21", "31"])]
        show(twoFamilies, first)
        testee.didWrite(hasContent: true)
        // The phone is an hour ahead
        Clock.mockNow(testData.now.addingTimeInterval(3600))
        XCTAssertEqual(press(), .goesOut(receiverIDs: ["30"]))
        Clock.mockNow(testData.now.addingTimeInterval(60))

        show(twoFamilies, [(by: "31", to: ["7", "10", "20", "21", "30"]), (by: "7", to: ["30"])] + first)

        XCTAssertEqual(receiverIDs, ["31"])
    }

    // MARK: - One page, one person, one conversation

    func test_update_withAnotherConversation_shouldBeRefused() {
        interactor.guardians = ["20": ["30", "31"]]
        show(family, [(by: "20", to: ["7", "30", "31"])], id: "1")

        show(["21": "StudentEnrollment"], [(by: "21", to: ["7"])], id: "2")

        XCTAssertEqual(receiverIDs, ["20", "30", "31"])
    }

    func test_case13_whenThePageHasEnded_shouldSendNothing() {
        interactor.guardians = ["20": ["30", "31"]]
        let written: [Written] = [(by: "20", to: ["7", "30", "31"])]
        show(family, written)
        testee.didWrite(hasContent: true)

        testee.end()
        show(family, written)
        testee.didWrite(hasContent: false)
        testee.chooseReplyAll()

        XCTAssertEqual(receiverIDs, [])
        XCTAssertEqual(press(), .stopped)
    }

    func test_case13_whileAnotherAccountWorks_shouldNotAskAndNotTakeItsNo() {
        isBusy = true
        show(family, withoutTheOtherGuardian)
        XCTAssertEqual(interactor.askCount, 0)
        XCTAssertEqual(testee.question, .failed)

        // WHEN the no comes while the other account works
        isBusy = false
        testee.askAgain()
        isBusy = true
        interactor.answer(NSError.instructureError("some message", code: HttpError.forbidden))
        // THEN
        XCTAssertEqual(testee.question, .failed)

        // WHEN the server answers again
        isBusy = false
        interactor.guardians = ["20": ["30", "31"]]
        show(family, withoutTheOtherGuardian)
        // THEN
        XCTAssertEqual(receiverIDs, ["20", "30", "31"])
    }

    // MARK: - Who can read it

    func test_unreached_whenOnlyAChildWithoutALoginIsInTheList_shouldSendNothing() {
        interactor.logins = ["20": false]

        // WHEN Canvas knows a guardian, or none
        for guardians in [["30"], []] as [Set<String>] {
            testee = makeReceivers()
            interactor.guardians = ["20": guardians]
            show(["20": "StudentEnrollment"], [(by: "7", to: ["20"])])
            // THEN
            XCTAssertEqual(testee.unreached.map(\.id), ["20"])
            XCTAssertEqual(testee.canWriteToGuardians, !guardians.isEmpty)
            XCTAssertEqual(testee.withoutLogin, [])
            XCTAssertEqual(receiverIDs, ["20"])
            XCTAssertEqual(canSend, false)
            testee.didWrite(hasContent: true)
            XCTAssertEqual(press(), .stopped)
        }
    }

    func test_unreached_whenSomebodyElseIsThere_shouldCountOnlyTheOwnFamily() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]
        interactor.logins = ["20": false, "21": true]
        let answer = { (people: [String: String?]) in
            self.testee = self.makeReceivers()
            self.show(people, [(by: self.testData.me, to: Array(people.keys))])
            self.testee.chooseReplyAll()
            return [self.testee.unreached.map(\.id), self.testee.withoutLogin.map(\.id)]
        }

        // WHEN the own guardian is there
        XCTAssertEqual(answer(["20": "StudentEnrollment", "30": "ObserverEnrollment"]), [[], []])

        // WHEN somebody can read it, but not for this child
        XCTAssertEqual(answer(["20": "StudentEnrollment", "10": "TeacherEnrollment"]), [[], ["20"]])
        XCTAssertEqual(answer(["20": "StudentEnrollment", "21": "StudentEnrollment"]), [[], ["20"]])
        XCTAssertEqual(answer(["20": "StudentEnrollment", "31": "ObserverEnrollment"]), [[], ["20"]])
        XCTAssertEqual(answer(["20": "StudentEnrollment", "21": "StudentEnrollment", "31": "ObserverEnrollment"]), [[], ["20"]])

        // WHEN Canvas has said that 21 is the brother or sister
        interactor.guardians = ["20": ["30"], "21": ["30"]]
        // THEN
        XCTAssertEqual(answer(["20": "StudentEnrollment", "21": "StudentEnrollment"]), [[], []])

        // WHEN both are small
        interactor.logins = ["20": false, "21": false]
        // THEN
        XCTAssertEqual(answer(["20": "StudentEnrollment", "21": "StudentEnrollment"]), [["20", "21"], []])
        XCTAssertEqual(testee.canWriteToGuardians, false)
    }

    func test_withoutLogin_besideAnotherFamily_shouldStopBeforeTheNamesAreRead() {
        interactor.guardians = ["20": ["30"], "21": ["31"]]
        interactor.logins = ["20": false, "21": true]
        let people = ["20": "StudentEnrollment", "21": "StudentEnrollment", "31": "ObserverEnrollment"]
        show(people, [(by: "7", to: ["20", "21", "31"])])
        testee.didWrite(hasContent: true)
        XCTAssertEqual(testee.families, .several(2))
        XCTAssertEqual(canSend, true)

        // WHEN
        XCTAssertEqual(press(), .stopped)
        // THEN
        XCTAssertEqual(testee.hasStoppedForReading, true)

        // WHEN
        XCTAssertEqual(press(), .readNamesFirst)
        testee.didOpenNames(line, in: "1")
        // THEN
        XCTAssertEqual(press(), .goesOut(receiverIDs: ["20", "21", "31"]))
    }

    func test_maybeUnread_shouldStopTheFirstPressOnly() {
        for logins in [[:], nil] as [[String: Bool]?] {
            testee = makeReceivers()
            interactor.logins = logins
            show(["20": "StudentEnrollment"], [(by: "7", to: ["20"])])
            testee.didWrite(hasContent: true)
            XCTAssertEqual(testee.maybeUnread.map(\.id), ["20"])
            XCTAssertEqual(testee.hasStoppedForReading, false)
            XCTAssertEqual(canSend, true)

            // WHEN
            XCTAssertEqual(press(), .stopped)
            // THEN
            XCTAssertEqual(testee.hasStoppedForReading, true)
            XCTAssertEqual(press(), .goesOut(receiverIDs: ["20"]))
            XCTAssertEqual(testee.hasStoppedForReading, false)
        }
    }

    func test_logins_whenNoAnswerComes_shouldHoldTheMessageForTenSecondsOnly() {
        let clock = DispatchQueue.test
        testee = makeReceivers(scheduler: clock.eraseToAnyScheduler())
        interactor.isLoginAnswerLate = true
        show(["20": "StudentEnrollment"], [(by: "7", to: ["20"])])
        testee.didWrite(hasContent: true)

        clock.advance(by: 9)
        XCTAssertEqual(testee.isAskingForLogins, true)
        XCTAssertEqual(testee.maybeUnread, [])
        XCTAssertEqual(press(), .stopped)

        // WHEN
        clock.advance(by: 1)
        // THEN the press from before sends nothing, and the button works
        XCTAssertEqual(testee.isAskingForLogins, false)
        XCTAssertEqual(testee.maybeUnread.map(\.id), ["20"])
        XCTAssertEqual(receiverIDs, ["20"])
        XCTAssertEqual(canSend, true)

        // WHEN the answer comes after all
        interactor.answerLogins(["20": false])
        clock.advance()
        // THEN
        XCTAssertEqual(testee.unreached.map(\.id), ["20"])
        XCTAssertEqual(testee.maybeUnread, [])
        XCTAssertEqual(canSend, false)
        XCTAssertEqual(interactor.loginAskCount, 1)
    }

    func test_logins_whenThePupilHasWrittenHere_shouldNotBeAsked() {
        show(["20": "StudentEnrollment"], [(by: "7", to: ["20"]), (by: "20", to: ["7"])])
        XCTAssertEqual(testee.maybeUnread, [])

        testee = makeReceivers(reader: .student)
        show(["20": "StudentEnrollment"], [(by: "7", to: ["20"])])
        XCTAssertEqual(testee.maybeUnread, [])

        XCTAssertEqual(interactor.loginAskCount, 0)
    }

    // MARK: - Private helpers

    private var isBusy = false

    private func makeReceivers(reader: AppEnvironment.App = .teacher, scheduler: AnySchedulerOf<DispatchQueue> = .immediate) -> TalkReceivers {
        .init(myID: testData.me, reader: reader, interactor: interactor, isBusy: { [unowned self] in isBusy }, scheduler: scheduler)
    }

    private var receiverIDs: [String] { testee.people.map(\.id) }
    private var line: TalkLine { TalkLine(of: testee) }

    /// As the page does it: the line stands there first.
    private var canSend: Bool {
        testee.didShow(line)
        return testee.canSend
    }

    private func press(draftID: String? = nil) -> TalkReceivers.Press {
        testee.didShow(line)
        return testee.press(line, draftID: draftID)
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
    /// Without a pupil nobody knows it. Nil if the question fails.
    var logins: [String: Bool]? = ["20": true, "21": true]
    private(set) var loginAskCount = 0
    var isLoginAnswerLate = false
    private let lateLogins = PassthroughSubject<[String: Bool], Error>()
    private var answers = PassthroughSubject<[String: Set<String>], Error>()

    func answer(_ guardians: [String: Set<String>]) { answers.send(guardians) }
    func answerLogins(_ logins: [String: Bool]) { lateLogins.send(logins) }
    func answer(_ error: Error) { answers.send(completion: .failure(error)) }

    func receivers(for recipients: [Recipient], in context: Context) -> AnyPublisher<FamilyReceivers, Error> {
        Empty().eraseToAnyPublisher()
    }

    func logins(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Bool], Error> {
        loginAskCount += 1
        if isLoginAnswerLate { return lateLogins.eraseToAnyPublisher() }
        guard let logins else { return Fail(error: URLError(.timedOut)).eraseToAnyPublisher() }
        return Just(logins).setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    func guardianIDs(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Set<String>], Error> {
        askCount += 1
        if let guardians { return Just(guardians).setFailureType(to: Error.self).eraseToAnyPublisher() }
        answers = .init()
        return answers.eraseToAnyPublisher()
    }
}
