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

final class ReceiverListTests: CoreTestCase {

    private static let testData = (
        group: Recipient(groupID: "7", name: "group 7", pupilIDs: ["2", "3"]),
        guardian4: Recipient(id: "4", name: "guardian 4", avatarURL: nil),
        guardian5: Recipient(id: "5", name: "guardian 5", avatarURL: nil),
        teacher: Recipient(id: "9", name: "teacher 9", avatarURL: nil)
    )
    private lazy var testData = Self.testData

    // MARK: - Count

    func test_countText() {
        // WHEN a guardian has two children in the group
        var receivers = makeReceivers([
            makeFamily("2", guardians: [testData.guardian4]),
            makeFamily("3", guardians: [testData.guardian4, testData.guardian5])
        ])
        // THEN
        XCTAssertEqual(makeList(receivers)?.countText, "2 students + 2 guardians")

        // WHEN there is one of each
        receivers = makeReceivers([makeFamily("2", guardians: [testData.guardian4])])
        // THEN
        XCTAssertEqual(makeList(receivers)?.countText, "1 student + 1 guardian")

        // WHEN nobody has a guardian
        receivers = makeReceivers([makeFamily("2", hasLogin: true), makeFamily("3", hasLogin: true)])
        // THEN
        XCTAssertEqual(makeList(receivers)?.countText, "2 students")

        // WHEN one of them gets nothing
        receivers = makeReceivers([makeFamily("2", hasLogin: true), makeFamily("3", hasLogin: false)])
        // THEN
        XCTAssertEqual(makeList(receivers)?.countText, "1 student")
    }

    func test_countText_whenTheReceiverIsEverybodyInTheCourse() {
        let everybody = Recipient(ids: ["2", "4", "9", "10", "8", "7"], name: "everybody", avatarURL: nil)
        var receivers = makeReceivers([makeFamily("2", guardians: [testData.guardian4])])
        receivers.teachers = [Recipient(ids: ["9", "10"], name: "everybody", avatarURL: nil)]
        receivers.others = [Recipient(ids: ["8", "7"], name: "everybody", avatarURL: nil)]
        receivers.names = ["9": "teacher 9", "10": "teacher 10", "8": "guardian 8", "7": "person 7"]

        // WHEN the app knows that 8 is a guardian, and nothing about 7
        receivers.otherGuardianIDs = ["8"]
        var testee = makeList(receivers, of: everybody)
        // THEN
        XCTAssertEqual(testee?.countText, "1 student + 2 guardians + 2 teachers + 1 more")
        XCTAssertEqual(testee?.teachers.map(\.name), ["teacher 9", "teacher 10"])
        XCTAssertEqual(testee?.otherGuardians.map(\.name), ["guardian 8"])
        XCTAssertEqual(testee?.others.map(\.name), ["person 7"])

        // WHEN there is one teacher
        receivers.teachers = [Recipient(ids: ["9"], name: "everybody", avatarURL: nil)]
        receivers.others = []
        testee = makeList(receivers, of: everybody)
        // THEN
        XCTAssertEqual(testee?.countText, "1 student + 1 guardian + 1 teacher")
    }

    func test_countText_withoutPupils() {
        // WHEN the only pupil gets nothing
        var receivers = makeReceivers([makeFamily("2", hasLogin: false)])
        // THEN
        XCTAssertEqual(makeList(receivers)?.countText, "0 students")

        // WHEN the group is empty
        receivers = makeReceivers([], groups: ["7": []])
        // THEN
        XCTAssertEqual(makeList(receivers)?.countText, "0 students")
        XCTAssertEqual(makeList(receivers)?.isEmpty, true)

        // WHEN another receiver has only guardians, and one of them has the pupil in the group
        receivers = makeReceivers([makeFamily("2", guardians: [testData.guardian4])])
        receivers.others = [Recipient(ids: ["8"], name: "all guardians", avatarURL: nil)]
        receivers.names = ["8": "guardian 8"]
        receivers.otherGuardianIDs = ["8"]
        // THEN
        XCTAssertEqual(makeList(receivers, of: Recipient(ids: ["4", "8"], name: "all guardians", avatarURL: nil))?.countText, "2 guardians")
    }

    // MARK: - People

    func test_people_shouldBeExactlyThoseWhoGetTheMessage() {
        var receivers = makeReceivers([
            makeFamily("3", guardians: [testData.guardian4, testData.guardian5]),
            makeFamily("2", hasLogin: false),
            makeFamily("1", guardians: [testData.guardian4])
        ], groups: ["7": ["1", "2", "3"]])
        receivers.teachers = [testData.teacher]

        let testee = makeList(receivers, of: nil)

        let shownIDs = (testee?.pupils ?? []).flatMap { [$0.id] + $0.guardians.flatMap(\.ids) } + (testee?.teachers.map(\.id) ?? [])
        XCTAssertEqual(Set(shownIDs), Set(receivers.targets.flatMap(\.receiverIDs)))
        XCTAssertEqual(testee?.pupils.map(\.name), ["name 1", "name 3"])
        XCTAssertEqual(testee?.unreached.map(\.name), ["name 2"])
    }

    func test_people_shouldBeOnlyThoseOfTheReceiver() {
        var receivers = makeReceivers([makeFamily("2", hasLogin: true), makeFamily("3", hasLogin: false), makeFamily("6", hasLogin: false)])
        receivers.teachers = [testData.teacher]

        // WHEN the pupil 6 is not in the group
        var testee = makeList(receivers)
        // THEN
        XCTAssertEqual(testee?.pupils.map(\.id), ["2"])
        XCTAssertEqual(testee?.unreached.map(\.id), ["3"])
        XCTAssertEqual(testee?.teachers, [])

        // WHEN the receiver is a whole course
        testee = makeList(receivers, of: Recipient(ids: ["2", "6"], name: "all", avatarURL: nil))
        // THEN
        XCTAssertEqual(testee?.pupils.map(\.id), ["2"])
        XCTAssertEqual(testee?.unreached.map(\.id), ["6"])
    }

    func test_people_whenThereIsOneFamilyAndATeacher_shouldNotShowTheTeacherInTheGroup() {
        // The teacher is in the same conversation then
        var receivers = makeReceivers([makeFamily("2", guardians: [testData.guardian4])])
        receivers.teachers = [testData.teacher]

        XCTAssertEqual(makeList(receivers)?.pupils.map(\.id), ["2"])
        XCTAssertEqual(makeList(receivers)?.teachers, [])
        XCTAssertEqual(makeList(receivers, of: nil)?.teachers.map(\.id), ["9"])
    }

    func test_init_whenANameIsMissing_shouldBeNil() {
        // WHEN the targets come from an older version
        let targets = [MessageTarget(name: "name 2", receiverIDs: ["2", "4"], isFamily: true)]
        // THEN
        XCTAssertNil(ReceiverList(of: nil, in: targets))

        // WHEN nobody knows who one of the course is
        var receivers = makeReceivers([makeFamily("2", hasLogin: true)])
        receivers.others = [Recipient(ids: ["7", "8"], name: "everybody", avatarURL: nil)]
        // THEN
        XCTAssertNil(makeList(receivers, of: nil))
    }

    // MARK: - Detail

    func test_detail() {
        XCTAssertEqual(makePerson(guardians: [testData.guardian4, testData.guardian5], hasLogin: true).detail, "guardian 4, guardian 5")
        XCTAssertEqual(
            makePerson(guardians: [testData.guardian4, testData.guardian5], hasLogin: false).detail,
            "guardian 4, guardian 5 · no login of their own"
        )
        XCTAssertEqual(makePerson(guardians: [testData.guardian4], hasLogin: nil).detail, "guardian 4")
        XCTAssertEqual(makePerson(guardians: [], hasLogin: true).detail, nil)
    }

    // MARK: - Private helpers

    private func makePerson(guardians: [Recipient], hasLogin: Bool?) -> ReceiverList.Person {
        .init(id: "2", name: "name 2", guardians: guardians, hasLogin: hasLogin)
    }

    private func makeFamily(_ id: String, guardians: [Recipient] = [], hasLogin: Bool? = nil) -> PupilFamily {
        .init(pupil: Recipient(id: id, name: "name \(id)", avatarURL: nil), guardians: guardians, hasLogin: hasLogin)
    }

    private func makeReceivers(_ families: [PupilFamily], groups: [String: [String]] = ["7": ["2", "3"]]) -> FamilyReceivers {
        .init(families: families, teachers: [], others: [], pupilIDsByGroup: groups)
    }

    private func makeList(_ receivers: FamilyReceivers, of recipient: Recipient? = ReceiverListTests.testData.group) -> ReceiverList? {
        .init(
            of: recipient,
            in: receivers.targets,
            unreached: receivers.families.filter { !$0.canBeReached }.map { ($0, receivers.groupIDs(of: $0)) }
        )
    }
}
