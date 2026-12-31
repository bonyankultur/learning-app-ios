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
@testable import Teacher
import TestsFoundation
import XCTest

final class EmergencyContactsViewModelTests: TeacherTestCase {

    private static let testData = (
        path: "/courses/42/students/4711/emergency_contacts",
        contact: EmergencyContact(order: 1, name: "name 1", relation: "mother", mobile: "+46701740605"),
        answer: Data("""
            {"emergency_contacts": [{"order": 1, "name": "name 1", "relation": "mother", "mobile": "+46701740605"}]}
        """.utf8)
    )
    private lazy var testData = Self.testData

    private var testee: EmergencyContactsViewModel!
    private var session: RollCallSession!
    private var receiver: TelemetryReceiverMock!
    private var isOffline = false
    /// Whom the app has asked Canvas about, and its answer.
    private var askedGuardians: [GuardianOfPupil] = []
    private var answer: PassthroughSubject<GuardianTalk?, Never>!
    private var openedTalks: [GuardianTalk] = []
    private var chatPage: UIViewController?
    private var isChatOpen = false

    override func setUp() {
        super.setUp()
        receiver = .init()
        SchoolTelemetry.receiver = receiver
        SchoolTelemetry.forgetWhatHappened()
        session = .init(context: .course("42"), toolID: "7", env: environment)
        session.baseURL = .make("https://some.domain.com")
        session.finishOpening(.success(API()))
        testee = .init(pupil: .init(id: "4711", name: "first last"), session: session) { [weak self] in self?.isOffline == true }
    }

    override func tearDown() {
        testee = nil
        askedGuardians = []
        answer = nil
        openedTalks = []
        chatPage = nil
        isChatOpen = false
        session = nil
        SchoolTelemetry.forgetWhatHappened()
        SchoolTelemetry.receiver = nil
        receiver = nil
        super.tearDown()
    }

    // MARK: - States

    func test_contacts_shouldBeAskedForOnlyWhenThePageOpens() {
        var askCount = 0
        api.mock(withData: request) { [testData] request in
            askCount += 1
            return (testData.answer, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil), nil)
        }
        XCTAssertEqual(testee.state, .loading)
        XCTAssertEqual(askCount, 0)

        testee.pageDidAppear()
        testee.pageDidAppear()

        XCTAssertEqual(testee.state, .contacts([testData.contact]))
        XCTAssertEqual(askCount, 1)
    }

    func test_problem_whenThereAreNoContacts() {
        mock(Data("{\"emergency_contacts\": []}".utf8))

        testee.pageDidAppear()

        XCTAssertEqual(testee.state, .problem(.noContacts(firstName: "first")))
        XCTAssertEqual(receiver.errors.count, 0)
    }

    func test_problem_whenTheTeacherIsRefused() {
        mock(Data("{\"error\": \"refused\"}".utf8), code: 403)

        testee.pageDidAppear()

        XCTAssertEqual(testee.state, .problem(.refused(firstName: "first")))
    }

    func test_problem_whenTheServerHasAFaultOrIsOlder() {
        for code in [503, 404] {
            mock(nil, code: code)

            testee.load()

            XCTAssertEqual(testee.state, .problem(.failed))
        }
    }

    func test_problem_whenThereIsNoInternet_shouldLoadAgainLater() {
        isOffline = true
        api.mock(request, data: nil, error: URLError(.notConnectedToInternet))

        // WHEN
        testee.pageDidAppear()
        // THEN
        XCTAssertEqual(testee.state, .problem(.offline))

        // WHEN
        isOffline = false
        mock(testData.answer)
        testee.load()
        // THEN
        XCTAssertEqual(testee.state, .contacts([testData.contact]))
    }

    func test_problemText() {
        let problems: [CallHomeProblem] = [.noContacts(firstName: "first"), .offline, .refused(firstName: "first"), .failed, .noPupils]

        XCTAssertEqual(problems.map(\.text), [
            "There are no contacts for first.",
            "The contacts can not be shown without the internet.",
            "You can not see the contacts for first.",
            "The contacts could not be loaded.",
            "There are no students in this group."
        ])
        XCTAssertEqual(problems.map(\.canTryAgain), [false, true, false, true, false])
    }

    // MARK: - Write

    func test_canWrite_shouldNeedAnAccountOfSomebodyElse() {
        XCTAssertEqual(testee.canWrite(to: makeContact(id: "30")), true)
        XCTAssertEqual(testee.canWrite(to: makeContact(id: nil)), false)
        XCTAssertEqual(testee.canWrite(to: makeContact(id: environment.currentSession?.userID)), false)
    }

    func test_write_withTwoFastTaps_shouldOpenOnePageForThisGuardian() {
        let (first, second) = showContactsWithAChat()

        // WHEN
        testee.write(to: second)
        testee.write(to: second)
        testee.write(to: first)
        // THEN
        XCTAssertEqual(askedGuardians, [makeGuardian("31")])
        XCTAssertEqual(testee.askedContact, second)

        // WHEN
        let talk = GuardianTalk(guardian: makeGuardian("31"), name: "some name", courseName: "some class", conversationID: nil)
        answer.send(talk)
        testee.write(to: second)
        testee.write(to: first)
        // THEN
        XCTAssertEqual(openedTalks, [talk])
        XCTAssertEqual(askedGuardians.count, 1)
        XCTAssertEqual(testee.askedContact, nil)
        XCTAssertEqual(testee.refusedContact, nil)
    }

    func test_write_whenItIsNotPossible_shouldSayItAndKeepTheContacts() {
        let (first, second) = showContactsWithAChat()

        // WHEN Canvas does not name the person as a guardian any more, or does not answer
        testee.write(to: first)
        answer.send(nil)
        // THEN
        XCTAssertEqual(openedTalks, [])
        XCTAssertEqual(testee.refusedContact, first)
        XCTAssertEqual(EmergencyContactsViewModel.refusalText(for: first), "You cannot write to name right now.")
        XCTAssertEqual(testee.state, .contacts([first, second]))

        // WHEN the teacher tries it again
        testee.write(to: first)
        // THEN
        XCTAssertEqual(testee.refusedContact, nil)
        XCTAssertEqual(askedGuardians.count, 2)
    }

    func test_write_whenThePageHasClosedBeforeTheAnswer_shouldOpenNothing() {
        let (first, _) = showContactsWithAChat()
        testee.write(to: first)

        testee.pageDidDisappear()
        answer.send(GuardianTalk(guardian: makeGuardian("30"), name: "some name", courseName: "some class", conversationID: nil))

        XCTAssertEqual(openedTalks, [])
        XCTAssertEqual(testee.state, .loading)
    }

    func test_write_whenTheTeacherCallsBeforeTheAnswer_shouldOpenNothing() {
        let (first, second) = showContactsWithAChat()
        testee.write(to: first)

        testee.willCall()
        answer.send(GuardianTalk(guardian: makeGuardian("30"), name: "some name", courseName: "some class", conversationID: nil))

        XCTAssertEqual(openedTalks, [])
        XCTAssertEqual(testee.askedContact, nil)
        XCTAssertEqual(testee.refusedContact, nil)
        XCTAssertEqual(testee.state, .contacts([first, second]))
    }

    func test_contacts_whileTheChatCoversThem_shouldNotBeAskedForAgain() {
        let (first, second) = showContactsWithAChat()
        testee.write(to: first)
        answer.send(GuardianTalk(guardian: makeGuardian("30"), name: "some name", courseName: "some class", conversationID: nil))
        api.mock(withData: request) { _ in
            XCTFail("The server would write down a second look")
            return (nil, nil, nil)
        }

        // WHEN the chat opens, and the teacher comes back
        testee.pageDidDisappear()
        testee.pageDidAppear()
        // THEN
        XCTAssertEqual(testee.state, .contacts([first, second]))

        // WHEN the contacts close
        isChatOpen = false
        testee.pageDidDisappear()
        // THEN
        XCTAssertEqual(testee.state, .loading)
    }

    // MARK: - Wait

    func test_wait_shouldBeLongAfterItsLimit() {
        let testee = CallHomeWait(limit: 0.1)
        testee.start()
        XCTAssertEqual(testee.isLong, false)

        waitUntil(5, shouldFail: true) { testee.isLong }

        // WHEN the answer has come
        testee.stop()
        XCTAssertEqual(testee.isLong, false)
    }

    func test_wait_whenTheAnswerComesInTime_shouldNotBecomeLong() {
        let testee = CallHomeWait(limit: 0.1)
        testee.start()

        testee.stop()

        waitUntil(0.5) { testee.isLong }
        XCTAssertEqual(testee.isLong, false)
    }

    // MARK: - Private

    func test_contacts_whenTheTeacherGoesFromOnePupilToAnother_shouldBeThoseOfTheSecond() {
        let first = mock(testData.answer)
        first.suspend()
        let list = AttendanceViewModel(session: session)
        testee = list.makeContacts(of: .init(id: "4711", name: "first last"))
        testee.pageDidAppear()
        testee.pageDidDisappear()

        // WHEN
        let next = list.makeContacts(of: .init(id: "4712", name: "other last"))
        let request = URLRequest(url: URL(string: "/courses/42/students/4712/emergency_contacts", relativeTo: session.baseURL)!)
        api.mock(request, data: Data("{\"emergency_contacts\": []}".utf8))
        next.pageDidAppear()
        first.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(next.state, .problem(.noContacts(firstName: "other")))
        XCTAssertEqual(testee.state, .loading)
    }

    func test_contacts_whenThePageCloses_shouldBeForgotten() {
        mock(testData.answer)
        testee.pageDidAppear()

        testee.pageDidDisappear()

        XCTAssertEqual(testee.state, .loading)
    }

    func test_contacts_whenTheyComeAfterThePageHasClosed_shouldNotBeKept() {
        let answer = mock(testData.answer)
        answer.suspend()
        testee.pageDidAppear()
        testee.pageDidDisappear()

        answer.resume()
        drainMainQueue()

        XCTAssertEqual(testee.state, .loading)
    }

    func test_reports_shouldNotSayWhoseContactsTheyAre() {
        mock(testData.answer, code: 500)

        testee.pageDidAppear()

        XCTAssertEqual(receiver.errors.map { $0.fields["step"] }, ["attendance contacts"])
        XCTAssertEqual(receiver.errors.first?.fields["source"], "EmergencyContactsViewModel")
        XCTAssertEqual(receiver.logs.isEmpty, false)
        let sent = (receiver.errors + receiver.logs).flatMap(\.fields.values).joined(separator: " ")
        for secret in ["4711", "42", "first", "name 1", "46701740605"] {
            XCTAssertEqual(sent.contains(secret), false, secret)
        }
    }

    // MARK: - Private helpers

    private func makeContact(order: Int = 1, id: String?) -> EmergencyContact {
        EmergencyContact(order: order, name: "name \(order)", relation: nil, mobile: nil, canvasUserID: id)
    }

    private func makeGuardian(_ id: String) -> GuardianOfPupil {
        .init(id: id, contactName: id == "30" ? "name 1" : "name 2", pupilID: "4711", pupilName: "first last", course: .course("42"))
    }

    /// Two guardians, and each has an account.
    private func showContactsWithAChat() -> (first: EmergencyContact, second: EmergencyContact) {
        let chat = GuardianChat(
            find: { [unowned self] in
                askedGuardians.append($0)
                answer = .init()
                return answer.eraseToAnyPublisher()
            },
            open: { [unowned self] in
                openedTalks.append($0)
                chatPage = UIViewController()
                isChatOpen = true
                return chatPage
            },
            isOpen: { [unowned self] _ in isChatOpen }
        )
        testee = .init(pupil: .init(id: "4711", name: "first last"), session: session, chat: chat) { false }
        mock(Data("""
            {"emergency_contacts": [
                {"order": 1, "name": "name 1", "canvas_user_id": "30"},
                {"order": 2, "name": "name 2", "canvas_user_id": "31"}
            ]}
        """.utf8))
        testee.pageDidAppear()
        let contacts = (makeContact(order: 1, id: "30"), makeContact(order: 2, id: "31"))
        XCTAssertEqual(testee.state, .contacts([contacts.0, contacts.1]))
        return contacts
    }

    private var request: URLRequest { URLRequest(url: URL(string: testData.path, relativeTo: session.baseURL)!) }

    @discardableResult
    private func mock(_ data: Data?, code: Int = 200) -> APIMock {
        api.mock(request, data: data, response: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil))
    }
}
