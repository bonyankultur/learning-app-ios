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

final class TalkLineTests: CoreTestCase {

    private static let testData = (
        me: "7",
        pupil: "Pupil1 Name1",
        guardian: "Guardian1 Name1",
        guardian2: "Guardian2 Name1",
        pupil2: "Pupil2 Name2",
        teacher: "Teacher1 Name3",
        teacher2: "Teacher2 Name4"
    )
    private lazy var testData = Self.testData

    private var receivers: TalkReceivers!
    private var interactor: FamilyInteractorStub!
    private var lastID = 100

    override func setUp() {
        super.setUp()
        interactor = .init()
        receivers = makeReceivers()
    }

    override func tearDown() {
        receivers = nil
        interactor = nil
        super.tearDown()
    }

    // MARK: - Names

    func test_text_shouldNameTheFamilyAndCountOnlyTeachers() {
        interactor.guardians = ["20": ["30", "31"]]
        // WHEN one teacher
        show([pupil, guardian, guardian2, teacher], by: "20")
        // THEN
        var testee = TalkLine(of: receivers)
        XCTAssertEqual(testee.kind, .names)
        XCTAssertEqual(testee.text, ListFormatter.localizedString(from: ["Pupil1", "Guardian1", "Guardian2", testData.teacher]))
        XCTAssertEqual(testee.receiverIDs, ["10", "20", "30", "31"])
        XCTAssertEqual(testee.notes, [])

        // WHEN two teachers
        receivers = makeReceivers()
        show([pupil, guardian, guardian2, teacher, teacher2], by: "20")
        // THEN
        testee = TalkLine(of: receivers)
        XCTAssertEqual(testee.text, ListFormatter.localizedString(from: ["Pupil1", "Guardian1", "Guardian2", "2 teachers"]))
        XCTAssertEqual(testee.spokenText, "To " + testee.text)
    }

    func test_text_whenTwoHaveTheSameFirstName_shouldHaveBothWithTheFamilyName() {
        interactor.guardians = ["20": ["30"]]
        show([pupil, ("30", "pupil1 Name5", "ObserverEnrollment")], by: "20")

        XCTAssertEqual(TalkLine(of: receivers).text, ListFormatter.localizedString(from: [testData.pupil, "pupil1 Name5"]))
    }

    func test_names_withATitle_shouldKeepItWithTheNextWord() {
        let names = [
            "Ustadha Name1 Family1", "ustadh Name2 Family2", "Dr. Name3 Family3", "Imam", "Name5 Family5", "Ustadha Name6 Family6", "Ustadha Name6 Family7"
        ]
        let people = names.enumerated().map { TalkReceivers.Person(id: "\($0)", name: $1, part: .guardian, isOnlyTeacher: false) }

        let testee = TalkNames(people)

        XCTAssertEqual(
            people.map(testee.name(of:)),
            ["Ustadha Name1", "ustadh Name2", "Dr. Name3", "Imam", "Name5", "Ustadha Name6 Family6", "Ustadha Name6 Family7"]
        )
    }

    func test_titles_shouldHaveFirstNamesForAllAndNeverAPartOfAName() {
        let people = [("Ustadha Name1 Family1", FamilyAnswer.Part.teacher), ("Name2 Family2", .pupil), ("Name3 Family3", .unknown)]
            .enumerated()
            .map { TalkReceivers.Person(id: "\($0)", name: $1.0, part: $1.1, isOnlyTeacher: $1.1 == .teacher) }

        let testee = TalkNames(people, isForTitle: true)

        XCTAssertEqual(testee.titles(of: people), [
            ListFormatter.localizedString(from: ["Ustadha Name1", "Name2", "Name3"]),
            "Ustadha Name1, Name2 + 1 more",
            "Ustadha Name1 + 2 more"
        ])
        XCTAssertEqual(testee.titles(of: [people[1]]), ["Name2"])
        XCTAssertEqual(testee.titles(of: []), [""])
        // The line above the field still has the whole name
        XCTAssertEqual(TalkNames(people).name(of: people[2]), "Name3 Family3")
    }

    func test_text_ofSomebodyWithoutARole_shouldBeTheWholeName() {
        show([("30", testData.guardian, nil)], by: "30")

        XCTAssertEqual(TalkLine(of: receivers).text, testData.guardian)
    }

    func test_text_ofTeachersAlone_shouldBeNames() {
        show([teacher, teacher2], by: "10")
        receivers.chooseReplyAll()

        XCTAssertEqual(TalkLine(of: receivers).text, ListFormatter.localizedString(from: [testData.teacher, testData.teacher2]))
    }

    func test_text_withSeveralFamilies_shouldHaveTheNumbers() {
        interactor.guardians = ["20": ["30"], "21": []]
        show([pupil, guardian, pupil2], by: "20")
        receivers.chooseReplyAll()

        let testee = TalkLine(of: receivers)

        XCTAssertEqual(testee.kind, .several)
        XCTAssertEqual(testee.reasonItIsOff, nil)
        XCTAssertEqual(testee.text, "The answer goes to 2 families, 3 people.")
    }

    func test_text_withNobody_shouldAskForAChoice() {
        show([pupil], by: "99")

        let testee = TalkLine(of: receivers)

        XCTAssertEqual(testee.kind, .nobody)
        XCTAssertEqual(testee.text, "Choose who gets the answer")
        XCTAssertEqual(testee.reasonItIsOff, "Choose who gets the answer")
        XCTAssertEqual(testee.receiverIDs, [])
    }

    // MARK: - Guardians

    func test_whileTheGuardiansAreAskedFor_shouldSayWhyItWaits() {
        interactor.isLate = true
        show([pupil, guardian, guardian2], by: "30", to: ["20"])

        var testee = TalkLine(of: receivers)
        XCTAssertEqual(testee.waiting, .guardians)
        XCTAssertEqual(testee.notes, [])
        XCTAssertEqual(testee.spokenText.contains("Finding the guardians…"), true)
        XCTAssertEqual(testee.reasonItIsOff, "Finding the guardians…")

        // WHEN the person writes, and then the other guardian comes
        receivers.didWrite(hasContent: true)
        interactor.answers.send(["20": ["30", "31"]])
        // THEN the new name has a sign
        testee = TalkLine(of: receivers)
        XCTAssertEqual(testee.waiting, nil)
        XCTAssertEqual(testee.isStrong, true)
        XCTAssertEqual(testee.text, ListFormatter.localizedString(from: ["Pupil1", "Guardian1", "Guardian2 (new)"]))
        XCTAssertEqual(testee.spokenText, "To " + ListFormatter.localizedString(from: ["Pupil1", "Guardian1", "Guardian2, new"]))
    }

    func test_whenTheGuardiansAreNotFound_shouldOfferToTryAgain() {
        interactor.error = URLError(.notConnectedToInternet)
        show([pupil, guardian, guardian2], by: "30", to: ["20"])

        var testee = TalkLine(of: receivers)
        XCTAssertEqual(testee.canRetry, true)
        XCTAssertEqual(testee.notes, [.init(text: "The guardians could not be found. The message waits until they are.", isRed: true)])

        // WHEN Canvas says no
        interactor.error = NSError.instructureError("some message", code: HttpError.forbidden)
        receivers.askAgain()
        // THEN
        testee = TalkLine(of: receivers)
        XCTAssertEqual(testee.canRetry, false)
        XCTAssertEqual(testee.notes, [.init(text: "Guardian2 will not get the answer.", isRed: false)])
    }

    // MARK: - Who can read it

    func test_unreached_shouldSayWhatToDo() {
        interactor.logins = ["20": false, "21": false]
        interactor.guardians = ["20": ["30"]]
        show([pupil], by: "7", to: ["20"])
        let text = "Pupil1 has no login of their own, so nobody can read an answer here."
        XCTAssertEqual(TalkLine(of: receivers).notes, [.init(text: text + " Write a new message to the guardians instead.", isRed: true)])

        // WHEN there is no guardian
        interactor.guardians = [:]
        receivers = makeReceivers()
        show([pupil], by: "7", to: ["20"])
        // THEN
        XCTAssertEqual(TalkLine(of: receivers).notes, [.init(text: text, isRed: true)])

        // WHEN there are two
        receivers = makeReceivers()
        show([pupil, pupil2], by: "7", to: ["20", "21"])
        // THEN
        let names = ListFormatter.localizedString(from: ["Pupil1", "Pupil2"])
        XCTAssertEqual(
            TalkLine(of: receivers).notes,
            [.init(text: "These students have no login of their own, so nobody can read an answer here: \(names).", isRed: true)]
        )
    }

    func test_withoutLoginAndMaybeUnread_shouldBeRedAfterThePress() {
        for (logins, text) in [
            (["20": false], "Pupil1 has no login of their own and cannot read the answer alone."),
            ([:], "Pupil1 may not be able to read this message alone.")
        ] as [([String: Bool], String)] {
            interactor.logins = logins
            receivers = makeReceivers()
            show([pupil, teacher], by: "7", to: ["10", "20"])
            receivers.didWrite(hasContent: true)
            let testee = TalkLine(of: receivers)
            XCTAssertEqual(testee.notes, [.init(text: text, isRed: false)])
            receivers.didShow(testee)

            // WHEN
            XCTAssertEqual(receivers.press(testee, draftID: nil), .stopped)
            // THEN
            XCTAssertEqual(TalkLine(of: receivers).notes, [.init(text: text, isRed: true)])
        }
    }

    // MARK: - Private helpers

    private typealias Person = (id: String, name: String, role: String?)

    private var pupil: Person { ("20", testData.pupil, "StudentEnrollment") }
    private var pupil2: Person { ("21", testData.pupil2, "StudentEnrollment") }
    private var guardian: Person { ("30", testData.guardian, "ObserverEnrollment") }
    private var guardian2: Person { ("31", testData.guardian2, "ObserverEnrollment") }
    private var teacher: Person { ("10", testData.teacher, "TeacherEnrollment") }
    private var teacher2: Person { ("11", testData.teacher2, "TeacherEnrollment") }

    private func makeReceivers() -> TalkReceivers {
        .init(myID: testData.me, reader: .teacher, interactor: interactor, isBusy: { false }, scheduler: .immediate)
    }

    /// - parameters:
    ///   - to: Nil for everybody.
    private func show(_ people: [Person], by writerID: String, to receiverIDs: [String]? = nil) {
        let ids = people.map(\.id)
        let gotIt = Set((receiverIDs ?? ids) + [writerID, testData.me])
        let participants = people.map { person in
            APIConversationParticipant.make(id: person.id, name: person.name, common_courses: person.role.map { ["42": [$0]] } ?? [:])
        }
        lastID += 1
        let message = APIConversationMessage.make(id: "\(lastID)", author_id: writerID, participating_user_ids: gotIt.map { ID($0) })
        receivers.update(Conversation.make(
            from: .make(
                id: "1",
                participants: participants + [.make(id: testData.me, common_courses: [:])],
                audience: ids,
                context_code: "course_42",
                messages: [message]
            ),
            in: databaseClient
        ))
    }
}

private final class FamilyInteractorStub: FamilyInteractor {
    var guardians: [String: Set<String>] = [:]
    var logins: [String: Bool] = ["20": true, "21": true]
    var error: Error?
    var isLate = false
    let answers = PassthroughSubject<[String: Set<String>], Error>()

    func receivers(for recipients: [Recipient], in context: Context) -> AnyPublisher<FamilyReceivers, Error> {
        Empty().eraseToAnyPublisher()
    }

    func logins(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Bool], Error> {
        Just(logins).setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    func guardianIDs(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Set<String>], Error> {
        if isLate { return answers.eraseToAnyPublisher() }
        if let error { return Fail(error: error).eraseToAnyPublisher() }
        return Just(guardians).setFailureType(to: Error.self).eraseToAnyPublisher()
    }
}
