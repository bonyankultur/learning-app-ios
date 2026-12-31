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
import TestsFoundation
import XCTest

final class GuardianTalkInteractorTests: CoreTestCase {

    private static let testData = (
        guardian: "30",
        pupil: "20",
        course: Context.course("42"),
        name: "some name",
        courseName: "some class",
        date1: Date.make(year: 2025, month: 9, day: 15),
        date2: Date.make(year: 2025, month: 9, day: 16)
    )
    private lazy var testData = Self.testData

    private var testee: GuardianTalkInteractor!

    override func setUp() {
        super.setUp()
        testee = .init(env: environment)
        mockGuardians([makeGuardian(testData.guardian, of: [testData.pupil])])
        mockLists()
        mockCourse(name: testData.courseName)
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    // MARK: - May the teacher write

    func test_talk_whenThePersonIsAGuardianNow_shouldHaveTheNameOfCanvas() {
        assertTalk(name: testData.name, conversationID: nil)
    }

    func test_talk_whenThePersonIsNoGuardianOfThisPupilAnyMore_shouldBeNil() {
        // WHEN Canvas names nobody
        mockGuardians([])
        // THEN
        assertNoTalk()

        // WHEN it names only the other guardian
        mockGuardians([makeGuardian("31", of: [testData.pupil])])
        // THEN
        assertNoTalk()

        // WHEN the person is a guardian of another pupil in the class
        mockGuardians([makeGuardian(testData.guardian, of: ["21"])])
        // THEN
        assertNoTalk()
    }

    func test_talk_whenCanvasDoesNotSayIt_shouldBeNil() {
        api.mock(guardiansRequest, error: URLError(.notConnectedToInternet))

        assertNoTalk()
    }

    func test_talk_whenCanvasIsSlow_shouldBeNil() {
        testee = .init(env: environment, longestCheck: 0.1, longestSearch: 0.1)
        let answer = mockGuardians([makeGuardian(testData.guardian, of: [testData.pupil])])
        answer.suspend()

        assertNoTalk()
        answer.resume()
    }

    func test_talk_withTheOwnAccount_shouldBeNil() {
        mockGuardians([makeGuardian(currentSession.userID, of: [testData.pupil])])

        XCTAssertFirstValue(testee.talk(with: makeContact(id: currentSession.userID))) { XCTAssertEqual($0, nil) }
    }

    // MARK: - Names

    func test_courseName_whenTheTeacherHasAPrivateNameForTheClass_shouldBeTheRealOne() {
        mockCourse(name: "some private name", originalName: testData.courseName)
        assertTalk(name: testData.name, conversationID: nil)

        mockCourse(name: testData.courseName, originalName: "")
        assertTalk(name: testData.name, conversationID: nil)
    }

    func test_talk_whenNobodyKnowsTheNameOfTheClass_shouldBeNil() {
        mockCourse(name: nil)
        assertNoTalk()

        api.mock(courseRequest, error: URLError(.timedOut))
        assertNoTalk()
    }

    func test_contactText_shouldBeThereOnlyIfTheFirstNameIsNowhereInTheAccount() {
        let text = { [unowned self] (contactName: String, name: String) in
            makeTalk(contactName: contactName, name: name).contactText
        }

        XCTAssertEqual(text("first last", "first other"), nil)
        XCTAssertEqual(text("Élise last", "elise last"), nil)
        // WHEN the name has another order
        XCTAssertEqual(text("first last", "last first"), nil)
        // WHEN only one of them has a hyphen
        XCTAssertEqual(text("one-two last", "one two last"), nil)
        XCTAssertEqual(text("one two last", "one-two last"), nil)
        XCTAssertEqual(text("onetwo last", "one-two last"), nil)
        XCTAssertEqual(text("one-two last", "onetwo last"), nil)

        XCTAssertEqual(text("first last", "second last"), "The list of contacts says first last.")
        XCTAssertEqual(text("first l.", "second last"), "The list of contacts says first l.")
        // WHEN it is only a part of a word
        XCTAssertEqual(text("fir last", "first last"), "The list of contacts says fir last.")
        XCTAssertEqual(text("one-two last", "one last"), "The list of contacts says one-two last.")
    }

    func test_contactText_afterTheFirstMessage_shouldBeGone() {
        var talk = makeTalk(contactName: "first last", name: "second last")
        XCTAssertNotNil(talk.contactText)

        talk.hasWritten = true

        XCTAssertEqual(talk.contactText, nil)
    }

    // MARK: - A conversation with exactly these two

    func test_conversation_withExactlyTheseTwo_shouldBeTheNewestInAllLists() {
        mockLists(
            inbox: [makeConversation("1", date: testData.date1)],
            sent: [makeConversation("2", date: testData.date2)],
            archived: [makeConversation("3", date: testData.date1)]
        )

        assertTalk(name: testData.name, conversationID: "2")
    }

    func test_conversation_withSomebodyElseInIt_shouldNotCount() {
        let conversations = [
            // The pupil, the other guardian, and somebody whom only one of the two lists has
            makeConversation("1", people: [testData.guardian, testData.pupil]),
            makeConversation("2", people: [testData.guardian, "31"]),
            makeConversation("3", people: [testData.guardian, "31"], audience: [testData.guardian]),
            makeConversation("4", people: [testData.guardian], audience: [testData.guardian, "31"]),
            makeConversation("5", people: ["31"]),
            makeConversation("6", people: [])
        ]
        for conversation in conversations {
            mockLists(inbox: [conversation])

            assertTalk(name: testData.name, conversationID: nil)
        }
    }

    func test_conversation_ofAnotherClassOrWithoutAnswers_shouldNotCount() {
        mockLists(inbox: [
            makeConversation("1", course: "course_43"),
            makeConversation("2", course: nil),
            makeConversation("3", cannotReply: true)
        ])

        assertTalk(name: testData.name, conversationID: nil)
    }

    func test_conversation_whenTheTeacherIsAnAdministratorToo_shouldCount() {
        // Canvas gives the school in place of the class, and the name of the class
        mockLists(inbox: [makeConversation("1", course: "account_1", courseName: testData.courseName)])
        assertTalk(name: testData.name, conversationID: "1")

        // WHEN the message was written from the school or from another class
        for name in ["some school", "", nil] {
            mockLists(inbox: [makeConversation("1", course: "account_1", courseName: name)])
            // THEN
            assertTalk(name: testData.name, conversationID: nil)
        }
    }

    func test_conversation_onALaterPage_shouldBeFound() {
        let next = GetNextRequest<[APIConversation]>(path: "https://next.url")
        let header = ["Link": "<https://next.url>; rel=\"next\""]
        let response = HTTPURLResponse(url: .make(), statusCode: 200, httpVersion: nil, headerFields: header)
        api.mock(listRequest(nil), value: [makeConversation("1", people: [testData.guardian, "31"])], response: response)

        // WHEN
        api.mock(next, value: [makeConversation("2")])
        // THEN
        assertTalk(name: testData.name, conversationID: "2")

        // WHEN the later page does not come
        mockLists(sent: [makeConversation("3")])
        api.mock(listRequest(nil), value: [], response: response)
        api.mock(next, error: URLError(.timedOut))
        // THEN there can be a newer one in it
        assertTalk(name: testData.name, conversationID: nil)
    }

    func test_conversation_whenOneListIsMissing_shouldBeNil() {
        for scope in [nil, .sent, .archived] as [GetConversationsRequest.Scope?] {
            mockLists(inbox: [makeConversation("1")], sent: [makeConversation("1")], archived: [makeConversation("1")])
            api.mock(listRequest(scope), error: URLError(.timedOut))

            assertTalk(name: testData.name, conversationID: nil)
        }
    }

    // MARK: - Private helpers

    private var guardiansRequest: GetGuardiansRequest {
        .init(userID: currentSession.userID, course: testData.course, pupilIDs: [testData.pupil])
    }

    private func makeTalk(contactName: String, name: String) -> GuardianTalk {
        GuardianTalk(guardian: makeContact(id: testData.guardian, name: contactName), name: name, courseName: testData.courseName, conversationID: nil)
    }

    private var courseRequest: GetCourseRequest { .init(courseID: testData.course.id, include: []) }

    private func mockCourse(name: String?, originalName: String? = nil) {
        api.mock(courseRequest, value: .make(id: "42", name: name, original_name: originalName))
    }

    private func makeContact(id: String, name: String = "some name") -> GuardianOfPupil {
        .init(id: id, contactName: name, pupilID: testData.pupil, pupilName: "some pupil", course: testData.course)
    }

    private func assertTalk(name: String, conversationID: String?, line: UInt = #line) {
        let guardian = makeContact(id: testData.guardian)
        XCTAssertFirstValue(testee.talk(with: guardian)) {
            XCTAssertEqual(
                $0,
                GuardianTalk(guardian: guardian, name: name, courseName: Self.testData.courseName, conversationID: conversationID),
                line: line
            )
        }
    }

    private func assertNoTalk(line: UInt = #line) {
        XCTAssertFirstValue(testee.talk(with: makeContact(id: testData.guardian))) { XCTAssertEqual($0, nil, line: line) }
    }

    @discardableResult
    private func mockGuardians(_ guardians: [APIGuardiansResponse.Guardian]) -> APIMock {
        api.mock(guardiansRequest, value: .init(data: .init(user: .init(recipientsObservers: .init(
            nodes: guardians,
            pageInfo: APIPageInfo(endCursor: nil, hasNextPage: false)
        )))))
    }

    private func makeGuardian(_ id: String, of pupilIDs: [String]) -> APIGuardiansResponse.Guardian {
        .init(
            id: ID(id),
            name: testData.name,
            observerEnrollmentsConnection: .init(nodes: pupilIDs.map { .init(associatedUser: .init(id: ID($0))) })
        )
    }

    private func listRequest(_ scope: GetConversationsRequest.Scope?) -> GetConversationsRequest {
        .init(include: [], perPage: 100, scope: scope, filter: "course_42", secondFilter: "user_\(testData.guardian)")
    }

    private func mockLists(inbox: [APIConversation] = [], sent: [APIConversation] = [], archived: [APIConversation] = []) {
        api.mock(listRequest(nil), value: inbox)
        api.mock(listRequest(.sent), value: sent)
        api.mock(listRequest(.archived), value: archived)
    }

    /// - parameters:
    ///   - audience: Nil for the same people.
    private func makeConversation(
        _ id: String,
        people: [String] = ["30"],
        audience: [String]? = nil,
        course: String? = "course_42",
        courseName: String? = nil,
        date: Date? = nil,
        cannotReply: Bool = false
    ) -> APIConversation {
        .make(
            id: id,
            last_message_at: date ?? testData.date1,
            last_authored_message_at: nil,
            participants: (people + [currentSession.userID]).map { .make(id: $0) },
            audience: audience ?? people,
            context_name: courseName,
            context_code: course,
            cannot_reply: cannotReply
        )
    }
}
