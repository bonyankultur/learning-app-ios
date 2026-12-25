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

final class FamilyInteractorTests: CoreTestCase {

    private static let testData = (
        course: Context.course("42"),
        pupil1: APIPupil(id: "1", name: "pupil 1", hasLogin: true),
        pupil2: APIPupil(id: "2", name: "pupil 2", hasLogin: false),
        pupil3: APIPupil(id: "3", name: "pupil 3", hasLogin: false),
        teacher: Recipient(id: "9", name: "teacher 9", avatarURL: nil)
    )
    private lazy var testData = Self.testData

    // MARK: - Families

    func test_receivers_shouldGiveEachPupilTheOwnGuardians() {
        let receivers = makeReceivers(
            for: [makeRecipient("1"), makeRecipient("2"), testData.teacher],
            guardians: [makeGuardian("4", of: ["1", "2"]), makeGuardian("5", of: ["2"])]
        )

        XCTAssertEqual(receivers.families.map(\.receiverIDs), [["1", "4"], ["2", "4", "5"]])
        XCTAssertEqual(receivers.others, [testData.teacher])
    }

    func test_receivers_whenAGuardianIsChosenBesideTheChild_shouldNotGetASecondMessage() {
        let receivers = makeReceivers(
            for: [makeRecipient("1"), makeRecipient("4"), makeRecipient("5")],
            guardians: [makeGuardian("4", of: ["1"])]
        )

        XCTAssertEqual(receivers.families.map(\.receiverIDs), [["1", "4"]])
        XCTAssertEqual(receivers.others.flatMap(\.ids), ["5"])
    }

    func test_receivers_whenAllPeopleOfTheCourseAreOneReceiver_shouldFindThePupils() {
        let all = Recipient(ids: ["1", "2", "4", "9"], name: "all", avatarURL: nil)

        let receivers = makeReceivers(for: [all], guardians: [makeGuardian("4", of: ["1"])])

        XCTAssertEqual(receivers.families.map(\.receiverIDs), [["1", "4"], ["2"]])
        XCTAssertEqual(receivers.others.flatMap(\.ids), ["9"])
    }

    // MARK: - Login

    func test_family_withoutALogin() {
        let guardian = makeRecipient("4")

        // WHEN nobody can read it
        var testee = PupilFamily(pupil: makeRecipient("1"), guardians: [], hasLogin: false)
        XCTAssertEqual(testee.canBeReached, false)
        // WHEN a guardian can
        testee.guardians = [guardian]
        XCTAssertEqual(testee.canBeReached, true)
        XCTAssertEqual(testee.removal, .notPossible)

        // WHEN the pupil can read it
        testee = PupilFamily(pupil: makeRecipient("1"), guardians: [], hasLogin: true)
        XCTAssertEqual(testee.canBeReached, true)
        XCTAssertEqual(testee.removal, .free)

        // WHEN nobody knows
        testee = PupilFamily(pupil: makeRecipient("1"), guardians: [], hasLogin: nil)
        XCTAssertEqual(testee.canBeReached, true)
        XCTAssertEqual(testee.removal, .withWarning)
    }

    // MARK: - Rule

    func test_rule_shouldBeOnlyForTeachersInACourse() {
        XCTAssertEqual(GuardianRule.includesGuardians(sender: .teacher, context: .course("42")), true)
        XCTAssertEqual(GuardianRule.includesGuardians(sender: .teacher, context: .group("42")), false)
        XCTAssertEqual(GuardianRule.includesGuardians(sender: .teacher, context: nil), false)
        XCTAssertEqual(GuardianRule.includesGuardians(sender: .student, context: .course("42")), false)
        XCTAssertEqual(GuardianRule.includesGuardians(sender: .parent, context: .course("42")), false)
    }

    // MARK: - Server

    func test_live_shouldAskOnlyForTheChosenPupils() {
        api.mock(GetPupilsRequest(course: testData.course), value: [testData.pupil1, testData.pupil2])
        api.mock(
            GetGuardiansRequest(userID: currentSession.userID, course: testData.course, pupilIDs: ["2"]),
            value: makeResponse([makeGuardian("4", of: ["2"])])
        )

        XCTAssertFirstValue(FamilyInteractorLive(env: environment).receivers(for: [makeRecipient("2")], in: testData.course)) { receivers in
            XCTAssertEqual(receivers.families.map(\.receiverIDs), [["2", "4"]])
        }
    }

    func test_live_whenTheGuardiansCannotBeRead_shouldFail() {
        api.mock(GetPupilsRequest(course: testData.course), value: [testData.pupil1])
        api.mock(
            GetGuardiansRequest(userID: currentSession.userID, course: testData.course, pupilIDs: ["1"]),
            error: URLError(.timedOut)
        )

        XCTAssertFailure(FamilyInteractorLive(env: environment).receivers(for: [makeRecipient("1")], in: testData.course))
    }

    // MARK: - Private helpers

    private func makeReceivers(for recipients: [Recipient], guardians: [APIGuardiansResponse.Guardian]) -> FamilyReceivers {
        let chosenIDs = recipients.flatMap(\.ids)
        let pupils = [testData.pupil1, testData.pupil2, testData.pupil3].filter { chosenIDs.contains($0.id.value) }
        return FamilyInteractorLive.receivers(for: recipients, pupils: pupils, guardians: guardians)
    }

    private func makeRecipient(_ id: String) -> Recipient {
        Recipient(id: id, name: "name \(id)", avatarURL: nil)
    }

    private func makeGuardian(_ id: String, of pupilIDs: [String]) -> APIGuardiansResponse.Guardian {
        .init(
            id: ID(id),
            name: "guardian \(id)",
            avatarUrl: nil,
            observerEnrollmentsConnection: .init(nodes: pupilIDs.map { .init(associatedUser: .init(id: ID($0))) })
        )
    }

    private func makeResponse(_ guardians: [APIGuardiansResponse.Guardian]) -> APIGuardiansResponse {
        .init(data: .init(user: .init(recipientsObservers: .init(
            nodes: guardians,
            pageInfo: APIPageInfo(endCursor: nil, hasNextPage: false)
        ))))
    }
}
