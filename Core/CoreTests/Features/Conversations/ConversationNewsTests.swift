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
import XCTest

final class ConversationNewsTests: XCTestCase {

    private static let testData = (
        conversationID: "42",
        person1: LoginSession.make(userID: "1"),
        person2: LoginSession.make(userID: "2"),
        ownText: ConversationNews.OwnText(text: "some answer", date: Date(timeIntervalSince1970: 1_000_000))
    )
    private lazy var testData = Self.testData

    private var testee: ConversationNews!

    override func setUp() {
        super.setUp()
        testee = .init()
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    func test_messagesToKeep_shouldBeThoseThatArrivedAfterTheQuestion() {
        let question = ConversationNews.Question(of: testData.person1)
        XCTAssertEqual(keep(after: question), [])

        arrive("7", for: testData.person1)

        XCTAssertEqual(keep(after: question), ["7"])
        XCTAssertEqual(testee.messagesToKeep(in: "43", after: question), [])
        // A later question decides again
        XCTAssertEqual(keep(after: .init(of: testData.person1)), [])
        // and the first one is too old then
        XCTAssertEqual(keep(after: question), nil)
    }

    func test_messagesToKeep_whenAnotherPersonIsInTheSameConversation_shouldNotMix() {
        let question1 = ConversationNews.Question(of: testData.person1)
        let question2 = ConversationNews.Question(of: testData.person2)
        arrive("7", for: testData.person2)

        // WHEN the answer to the later question of the other person comes first
        XCTAssertEqual(keep(after: question2), ["7"])
        // THEN the one of this person still counts, without the message of the other
        XCTAssertEqual(keep(after: question1), [])
    }

    // MARK: - Own text

    func test_ownTextToKeep_shouldStandAgainstOlderQuestionsOnly() {
        let question = ConversationNews.Question(of: testData.person1)
        let otherPerson = ConversationNews.Question(of: testData.person2)
        XCTAssertEqual(ownText(after: question), nil)

        testee.didWrite(testData.ownText, in: testData.conversationID, of: testData.person1.uniqueID)

        XCTAssertEqual(ownText(after: question), testData.ownText)
        XCTAssertEqual(ownText(after: otherPerson), nil)
        XCTAssertEqual(ownText(after: .init(of: testData.person1)), nil)

        testee.forget(testData.person1)
        XCTAssertEqual(ownText(after: question), nil)
    }

    func test_ownTextToKeep_whenTheAnswerKnowsIt_shouldBeNil() {
        let question = ConversationNews.Question(of: testData.person1)
        testee.didWrite(testData.ownText, in: testData.conversationID, of: testData.person1.uniqueID)

        XCTAssertEqual(ownText(after: question, lastAuthoredAt: testData.ownText.date.addingTimeInterval(-60)), testData.ownText)
        XCTAssertEqual(ownText(after: question, lastAuthoredAt: testData.ownText.date), nil)
    }

    private func ownText(after question: ConversationNews.Question, lastAuthoredAt: Date? = nil) -> ConversationNews.OwnText? {
        testee.ownTextToKeep(in: testData.conversationID, after: question, lastAuthoredAt: lastAuthoredAt)
    }

    // MARK: - State

    func test_stateToKeep_whenTheTalkWasRead_shouldStandAgainstOlderQuestionsOnly() {
        let question = ConversationNews.Question(of: testData.person1)
        let otherPerson = ConversationNews.Question(of: testData.person2)
        XCTAssertEqual(state(after: question), nil)

        testee.didRead(testData.conversationID, isArchived: false, for: question)

        XCTAssertEqual(state(after: question), .read)
        XCTAssertEqual(state(after: otherPerson), nil)
        XCTAssertEqual(testee.stateToKeep(in: "43", after: question), nil)
        XCTAssertEqual(state(after: .init(of: testData.person1)), nil)

        testee.didRead(testData.conversationID, isArchived: true, for: question)
        XCTAssertEqual(state(after: question), .archived)
    }

    func test_didRead_whenSomebodyHasWrittenBeforeTheAnswer_shouldNotStandAgainstTheNextQuestion() {
        let first = ConversationNews.Question(of: testData.person1)
        let second = ConversationNews.Question(of: testData.person1)

        // WHEN the first answer says read, and the second one says unread because of the new message
        testee.didRead(testData.conversationID, isArchived: false, for: first)

        XCTAssertEqual(state(after: second), nil)
        XCTAssertEqual(mustTellThatItIsRead(after: second), true)
    }

    func test_didRead_whenThePhoneHasChangedItSince_shouldKeepTheLaterTime() {
        // WHEN the server has taken "read" after two questions
        let first = ConversationNews.Question(of: testData.person1)
        let ofTheList = ConversationNews.Question(of: testData.person1)
        testee.stateWillChange(to: .read, in: testData.conversationID, of: testData.person1)(true)
        testee.didRead(testData.conversationID, isArchived: false, for: first)
        // THEN the row does not become unread again
        XCTAssertEqual(state(after: ofTheList), .read)

        // WHEN the person makes it unread after the question
        let third = ConversationNews.Question(of: testData.person1)
        let didArrive = testee.stateWillChange(to: .unread, in: testData.conversationID, of: testData.person1)
        testee.didRead(testData.conversationID, isArchived: false, for: third)
        // THEN
        XCTAssertEqual(state(after: third), .unread)
        didArrive(true)
        testee.didRead(testData.conversationID, isArchived: false, for: third)
        XCTAssertEqual(state(after: third), .unread)
        XCTAssertEqual(mustTellThatItIsRead(), false)
    }

    func test_stateToKeep_whileTheChangeIsOnItsWay_shouldStandAgainstAllQuestions() {
        let didArrive = testee.stateWillChange(to: .archived, in: testData.conversationID, of: testData.person1)
        let question = ConversationNews.Question(of: testData.person1)
        XCTAssertEqual(state(after: question), .archived)

        // WHEN the server has it, a question from before still does not know it
        didArrive(true)
        XCTAssertEqual(state(after: question), .archived)
        XCTAssertEqual(state(after: .init(of: testData.person1)), nil)
    }

    func test_stateToKeep_whenTheServerRefusesTheChange_shouldBeNil() {
        let question = ConversationNews.Question(of: testData.person1)
        let first = testee.stateWillChange(to: .archived, in: testData.conversationID, of: testData.person1)
        let second = testee.stateWillChange(to: .unread, in: testData.conversationID, of: testData.person1)

        // WHEN it is not the last change
        first(false)
        XCTAssertEqual(state(after: question), .unread)

        // WHEN it is the last one
        second(false)
        XCTAssertEqual(state(after: question), nil)
    }

    func test_mustTellThatItIsRead_whenTheServerHearsItAlready_shouldBeFalse() {
        XCTAssertEqual(mustTellThatItIsRead(), true)

        // WHEN it is on its way
        let first = testee.stateWillChange(to: .read, in: testData.conversationID, of: testData.person1)
        let question = ConversationNews.Question(of: testData.person1)
        XCTAssertEqual(mustTellThatItIsRead(after: question), false)
        // WHEN it has arrived
        first(true)
        XCTAssertEqual(mustTellThatItIsRead(after: question), false)
        // WHEN a new message has made it unread since
        XCTAssertEqual(mustTellThatItIsRead(), true)

        // WHEN it does not arrive
        testee.stateWillChange(to: .read, in: testData.conversationID, of: testData.person1)(false)
        XCTAssertEqual(mustTellThatItIsRead(), true)
    }

    func test_mustTellThatItIsRead_whenThePersonHasMadeItUnread_shouldBeFalseUntilTheyOpenIt() {
        testee.stateWillChange(to: .unread, in: testData.conversationID, of: testData.person1)(true)
        XCTAssertEqual(mustTellThatItIsRead(), false)
        testee.didOpen(testData.conversationID, of: testData.person2)
        XCTAssertEqual(mustTellThatItIsRead(), false)
        testee.didOpen(testData.conversationID, of: testData.person1)
        XCTAssertEqual(mustTellThatItIsRead(), true)

        // WHEN the server has refused it
        testee.stateWillChange(to: .unread, in: testData.conversationID, of: testData.person1)(false)
        XCTAssertEqual(mustTellThatItIsRead(), true)

        // WHEN the person has read it on another device since
        testee.stateWillChange(to: .unread, in: testData.conversationID, of: testData.person1)(true)
        testee.didRead(testData.conversationID, isArchived: false, for: .init(of: testData.person1))
        XCTAssertEqual(mustTellThatItIsRead(), true)
    }

    private func mustTellThatItIsRead(after question: ConversationNews.Question? = nil) -> Bool {
        testee.mustTellThatItIsRead(testData.conversationID, after: question ?? .init(of: testData.person1))
    }

    func test_forget_shouldForgetTheStatesOfThisPerson() {
        let question1 = ConversationNews.Question(of: testData.person1)
        let question2 = ConversationNews.Question(of: testData.person2)
        testee.didRead(testData.conversationID, isArchived: false, for: question1)
        testee.didRead(testData.conversationID, isArchived: false, for: question2)

        testee.forget(testData.person1)

        XCTAssertEqual(state(after: question1), nil)
        XCTAssertEqual(state(after: question2), .read)
    }

    private func state(after question: ConversationNews.Question) -> ConversationWorkflowState? {
        testee.stateToKeep(in: testData.conversationID, after: question)
    }

    func test_forget_shouldForgetOnlyThisPerson() {
        let question1 = ConversationNews.Question(of: testData.person1)
        let question2 = ConversationNews.Question(of: testData.person2)
        arrive("7", for: testData.person1)
        arrive("8", for: testData.person2)

        testee.forget(testData.person1)

        XCTAssertEqual(keep(after: question1), [])
        XCTAssertEqual(keep(after: question2), ["8"])
    }

    // MARK: - Private helpers

    private func arrive(_ messageID: String, for person: LoginSession) {
        testee.didArrive([messageID], in: testData.conversationID, for: .init(of: person))
    }

    private func keep(after question: ConversationNews.Question) -> Set<String>? {
        testee.messagesToKeep(in: testData.conversationID, after: question)
    }
}
