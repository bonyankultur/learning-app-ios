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
        pupil1: APICoursePerson(id: "1", name: "pupil 1", login_id: "some login", integration_id: nil),
        pupil2: APICoursePerson(id: "2", name: "pupil 2", login_id: nil, integration_id: nil),
        pupil3: APICoursePerson(id: "3", name: "pupil 3", login_id: "some login", integration_id: "utan-inloggning-3"),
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
        XCTAssertEqual(receivers.teachers, [testData.teacher])
        XCTAssertEqual(receivers.others, [])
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
        XCTAssertEqual(receivers.teachers.flatMap(\.ids), ["9"])
        XCTAssertEqual(receivers.others, [])
    }

    // MARK: - Groups

    func test_receivers_withAGroup_shouldHaveOneFamilyForEachPupil() {
        // The pupils 2 and 3 have no login, and 9 is a teacher in the group
        let receivers = makeReceivers(
            for: [makeGroup(["1", "2", "3", "9"])],
            guardians: [makeGuardian("4", of: ["1"]), makeGuardian("5", of: ["1"]), makeGuardian("6", of: ["2"])]
        )

        XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["1", "4", "5"], ["2", "6"]])
        XCTAssertEqual(receivers.families.map(\.canBeReached), [true, true, false])
        XCTAssertEqual(receivers.families.map(\.pupil.displayName), ["pupil 1", "pupil 2", "pupil 3"])
        XCTAssertEqual(receivers.pupilIDsByGroup, ["7": ["1", "2", "3"]])
    }

    func test_receivers_whenAPupilIsChosenAloneAndInAGroup_shouldGetOneMessage() {
        let receivers = makeReceivers(
            for: [makeGroup(["1", "2"]), makeRecipient("1"), testData.teacher],
            guardians: [makeGuardian("4", of: ["1", "2"])]
        )

        XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["1", "4"], ["2", "4"], ["9"]])
    }

    func test_receivers_whenOnePupilIsInTheGroup_shouldHaveTheNameOfThePupil() {
        let receivers = makeReceivers(for: [makeGroup(["1"])], guardians: [])

        XCTAssertEqual(receivers.families.map(\.pupil), [Recipient(id: "1", name: "pupil 1", avatarURL: nil)])
    }

    // MARK: - One conversation for each family

    func test_targets_withOnePupil_shouldHaveTheTeachersInTheSameConversation() {
        let receivers = makeReceivers(for: [makeRecipient("1"), testData.teacher], guardians: [makeGuardian("4", of: ["1"])])

        XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["1", "4", "9"]])
    }

    func test_targets_withSeveralPupils_shouldNeverMixFamilies() {
        let receivers = makeReceivers(
            for: [makeRecipient("1"), makeRecipient("2"), testData.teacher, makeRecipient("7"), makeRecipient("8")],
            guardians: [makeGuardian("4", of: ["1", "2"]), makeGuardian("5", of: ["2"])]
        )

        // The guardian of two pupils gets two messages, the teachers one, and guardians without their child are alone
        XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["1", "4"], ["2", "4", "5"], ["9"], ["7"], ["8"]])
        XCTAssertEqual(receivers.targets.map(\.isFamily), [true, true, false, false, false])
    }

    func test_targets_whenAPersonIsChosenTwoTimes_shouldHaveThemOnce() {
        let receivers = makeReceivers(
            for: [
                makeRecipient("1"), makeRecipient("2"), makeRecipient("5"), Recipient(ids: ["5", "6"], name: "all guardians", avatarURL: nil),
                testData.teacher, Recipient(ids: ["9"], name: "all teachers", avatarURL: nil)
            ],
            guardians: []
        )

        XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["1"], ["9"], ["5"], ["6"]])
    }

    func test_targets_shouldLeaveOutWhomNobodyCanReach() {
        // The second pupil has no login and no guardian
        var receivers = makeReceivers(for: [makeRecipient("1"), makeRecipient("2")], guardians: [])
        XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["1"]])

        receivers = makeReceivers(for: [makeRecipient("2")], guardians: [])
        XCTAssertEqual(receivers.targets, [])
    }

    // MARK: - Login

    func test_receivers_shouldSayWhoHasALogin() {
        let recipients = ["1", "2", "3"].map(makeRecipient)

        var receivers = makeReceivers(for: recipients, guardians: [])
        XCTAssertEqual(receivers.families.map(\.hasLogin), [true, false, false])

        // WHEN this teacher may not see the logins
        receivers = makeReceivers(for: recipients, guardians: [], areLoginsKnown: false)
        // THEN only the mark of the school counts
        XCTAssertEqual(receivers.families.map(\.hasLogin), [nil, nil, false])
    }

    func test_family_withoutALogin() {
        let guardian = makeRecipient("4")

        // WHEN nobody can read it
        var testee = PupilFamily(pupil: makeRecipient("1"), guardians: [], hasLogin: false)
        XCTAssertEqual(testee.canBeReached, false)
        // WHEN a guardian can
        testee.guardians = [guardian]
        XCTAssertEqual(testee.canBeReached, true)

        // WHEN the pupil can read it
        testee = PupilFamily(pupil: makeRecipient("1"), guardians: [], hasLogin: true)
        XCTAssertEqual(testee.canBeReached, true)

        // WHEN nobody knows
        testee = PupilFamily(pupil: makeRecipient("1"), guardians: [], hasLogin: nil)
        XCTAssertEqual(testee.canBeReached, true)
    }

    // MARK: - Rule

    func test_rule_shouldBeOnlyForTeachers() {
        XCTAssertEqual(GuardianRule.includesGuardians(sender: .teacher, context: .course("42")), true)
        XCTAssertEqual(GuardianRule.includesGuardians(sender: .teacher, context: .group("42")), true)
        XCTAssertEqual(GuardianRule.includesGuardians(sender: .teacher, context: nil), false)
        XCTAssertEqual(GuardianRule.includesGuardians(sender: .student, context: .course("42")), false)
        XCTAssertEqual(GuardianRule.includesGuardians(sender: .parent, context: .course("42")), false)
    }

    // MARK: - Server

    func test_live_shouldAskOnlyForTheChosenPupils() {
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .pupils), value: [testData.pupil1, testData.pupil2])
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .teachers), value: [])
        api.mock(GetLoginRightsRequest(course: testData.course), value: .init(view_user_logins: true, read_sis: true))
        api.mock(
            GetGuardiansRequest(userID: currentSession.userID, course: testData.course, pupilIDs: ["2"]),
            value: makeResponse([makeGuardian("4", of: ["2"])])
        )

        XCTAssertFirstValue(FamilyInteractorLive(env: environment).receivers(for: [makeRecipient("2")], in: testData.course)) { receivers in
            XCTAssertEqual(receivers.families.map(\.receiverIDs), [["2", "4"]])
        }
    }

    func test_live_whenTheGuardiansCannotBeRead_shouldFail() {
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .pupils), value: [testData.pupil1])
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .teachers), value: [])
        api.mock(GetLoginRightsRequest(course: testData.course), value: .init(view_user_logins: true, read_sis: true))
        api.mock(
            GetGuardiansRequest(userID: currentSession.userID, course: testData.course, pupilIDs: ["1"]),
            error: URLError(.timedOut)
        )

        XCTAssertFailure(FamilyInteractorLive(env: environment).receivers(for: [makeRecipient("1")], in: testData.course))
    }

    func test_live_inAGroup_shouldFindTheGuardiansInItsCourse() {
        api.mock(GetGroupRequest(id: "7"), value: .make(id: "7", course_id: "42"))
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .pupils), value: [testData.pupil1])
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .teachers), value: [])
        api.mock(GetLoginRightsRequest(course: testData.course), value: .init(view_user_logins: true, read_sis: true))
        api.mock(
            GetGuardiansRequest(userID: currentSession.userID, course: testData.course, pupilIDs: ["1"]),
            value: makeResponse([makeGuardian("4", of: ["1"])])
        )

        XCTAssertFirstValue(FamilyInteractorLive(env: environment).receivers(for: [makeRecipient("1")], in: .group("7"))) { receivers in
            XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["1", "4"]])
            // Canvas would leave the guardian out of a message in the group
            XCTAssertEqual(receivers.targets.map(\.course), [self.testData.course])
        }
    }

    func test_live_inAGroupWithoutACourse_shouldLeaveTheMessageAsItIs() {
        api.mock(GetGroupRequest(id: "7"), value: .make(id: "7", course_id: nil))
        let recipients = [makeRecipient("1")]

        XCTAssertFirstValue(FamilyInteractorLive(env: environment).receivers(for: recipients, in: .group("7"))) { receivers in
            XCTAssertEqual(receivers, FamilyReceivers(families: [], teachers: [], others: recipients, isOutsideCourse: true))
        }
    }

    func test_live_whenAGuardianBelongsToNobodyOfThem_shouldFail() {
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .pupils), value: [testData.pupil1])
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .teachers), value: [])
        api.mock(GetLoginRightsRequest(course: testData.course), value: .init(view_user_logins: true, read_sis: true))
        api.mock(
            GetGuardiansRequest(userID: currentSession.userID, course: testData.course, pupilIDs: ["1"]),
            value: makeResponse([makeGuardian("4", of: ["1"]), makeGuardian("5", of: ["7"])])
        )

        XCTAssertFailure(FamilyInteractorLive(env: environment).receivers(for: [makeRecipient("1")], in: testData.course))
    }

    func test_live_guardianIDs_shouldBeThoseOfEachPupil() {
        api.mock(
            GetGuardiansRequest(userID: currentSession.userID, course: testData.course, pupilIDs: ["1", "3"]),
            value: makeResponse([makeGuardian("4", of: ["1", "2"]), makeGuardian("5", of: ["2"])])
        )

        XCTAssertFirstValue(FamilyInteractorLive(env: environment).guardianIDs(ofPupils: ["1", "3"], in: testData.course)) { ids in
            XCTAssertEqual(ids, ["1": ["4"], "3": []])
        }
    }

    func test_live_logins_shouldHaveOnlyThoseThatAreKnownAndAskNothingAboutGuardians() {
        mockCourse(guardians: [], ofPupils: [])
        api.mock(
            GetGuardiansRequest(userID: currentSession.userID, course: testData.course, pupilIDs: ["1", "2", "8"]),
            error: URLError(.timedOut)
        )
        let logins = { FamilyInteractorLive(env: self.environment).logins(ofPupils: ["1", "2", "8"], in: self.testData.course) }

        XCTAssertFirstValue(logins()) { XCTAssertEqual($0, ["1": true, "2": false]) }

        // WHEN this teacher may not see it
        api.mock(GetLoginRightsRequest(course: testData.course), value: .init(view_user_logins: true, read_sis: false))
        // THEN
        XCTAssertFirstValue(logins()) { XCTAssertEqual($0, [:]) }
    }

    func test_live_whenNobodyIsAPupil_shouldNotAskTheServer() {
        SearchRecipient.save(.make(id: "4", common_courses: ["42": ["ObserverEnrollment"]]), filter: "", in: databaseClient)
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .pupils), error: URLError(.timedOut))
        let recipients = [makeRecipient("4")]

        XCTAssertFirstValue(FamilyInteractorLive(env: environment).receivers(for: recipients, in: testData.course)) { receivers in
            XCTAssertEqual(receivers.others, recipients)
            XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["4"]])
            XCTAssertEqual(receivers.targets.map(\.course), [self.testData.course])
        }
    }

    func test_live_whenGuardiansAndTeachersAreChosen_shouldNeverMixTwoFamilies() {
        let save = { (id: String, roles: [String]) in
            SearchRecipient.save(.make(id: ID(id), common_courses: ["42": roles]), filter: "", in: self.databaseClient)
        }
        save("4", ["ObserverEnrollment"])
        save("5", ["ObserverEnrollment"])
        save("9", ["TeacherEnrollment"])
        save("10", ["TaEnrollment"])
        save("11", ["TeacherEnrollment", "ObserverEnrollment"])

        // One guardian and the colleagues talk together
        XCTAssertEqual(liveTargets(of: ["4", "9", "10"]), [["4", "9", "10"]])
        XCTAssertEqual(liveTargets(of: ["4", "5"]), [["4"], ["5"]])
        XCTAssertEqual(liveTargets(of: ["4", "5", "9"]), [["9"], ["4"], ["5"]])
        // The teacher 11 is a guardian too, perhaps of another pupil
        XCTAssertEqual(liveTargets(of: ["4", "11"]), [["11"], ["4"]])
        // Only colleagues: the message goes out as it always has
        XCTAssertEqual(liveTargets(of: ["9", "10"]), nil)
        XCTAssertEqual(liveTargets(of: ["9", "11"]), nil)
    }

    /// Nil if the message goes out as it always has.
    private func liveTargets(of ids: [String]) -> [[String]]? {
        var targets: [[String]]?
        XCTAssertFirstValue(FamilyInteractorLive(env: environment).receivers(for: ids.map(makeRecipient), in: testData.course)) { receivers in
            targets = receivers.needsTargets ? receivers.targets.map(\.receiverIDs) : nil
        }
        return targets
    }

    func test_live_whenARoleIsNotKnown_shouldAskTheServer() {
        SearchRecipient.save(.make(id: "4", common_courses: [:]), filter: "", in: databaseClient)
        SearchRecipient.save(.make(id: "5", common_courses: ["42": ["some role"]]), filter: "", in: databaseClient)
        SearchRecipient.save(.make(id: "6", common_courses: ["42": ["ObserverEnrollment", "StudentEnrollment"]]), filter: "", in: databaseClient)
        SearchRecipient.save(.make(id: "7", common_courses: ["43": ["ObserverEnrollment"]]), filter: "", in: databaseClient)
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .pupils), error: URLError(.timedOut))

        for id in ["4", "5", "6", "7", "8"] {
            XCTAssertFailure(FamilyInteractorLive(env: environment).receivers(for: [makeRecipient(id)], in: testData.course))
        }
    }

    func test_live_whenTheServerNamesNoPupilAndNoTeacher_shouldTakeThemAsGuardians() {
        // The address book is empty, as after a new database
        mockCourse(guardians: [], ofPupils: [])

        XCTAssertFirstValue(FamilyInteractorLive(env: environment).receivers(for: [makeRecipient("4"), makeRecipient("5")], in: testData.course)) { receivers in
            XCTAssertEqual(receivers.needsTargets, true)
            XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["4"], ["5"]])
            XCTAssertEqual(receivers.targets.map(\.course), [self.testData.course, self.testData.course])
        }
    }

    func test_live_whenAPupilHasLeftTheGroup_shouldBeWithoutThem() {
        mockCourse(guardians: [makeGuardian("4", of: ["2"])], ofPupils: ["2"])
        api.mock(GetGroupUsersRequest(groupID: "7", isActiveOnly: true), value: [.make(id: "2")])

        // The teacher chose the group when 1 was in it
        let receivers = FamilyInteractorLive(env: environment).receivers(for: [makeGroup(["1", "2"])], in: testData.course)

        XCTAssertFirstValue(receivers) { receivers in
            XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["2", "4"]])
            XCTAssertEqual(receivers.targets.map(\.course), [self.testData.course])
        }
    }

    func test_live_whenAPupilHasLeftTheGroupButIsChosenToo_shouldKeepThem() {
        mockCourse(guardians: [], ofPupils: ["1", "2"])
        api.mock(GetGroupUsersRequest(groupID: "7", isActiveOnly: true), value: [.make(id: "2")])

        let receivers = FamilyInteractorLive(env: environment)
            .receivers(for: [makeGroup(["1", "2"]), makeRecipient("1")], in: testData.course)

        XCTAssertFirstValue(receivers) { receivers in
            XCTAssertEqual(receivers.families.map(\.receiverIDs), [["1"], ["2"]])
            XCTAssertEqual(receivers.pupilIDsByGroup, ["7": ["2"]])
        }
    }

    func test_live_whenAllHaveLeftTheGroup_shouldHaveNoReceivers() {
        mockCourse(guardians: [], ofPupils: [])
        api.mock(GetGroupUsersRequest(groupID: "7", isActiveOnly: true), value: [])

        XCTAssertFirstValue(FamilyInteractorLive(env: environment).receivers(for: [makeGroup(["1"])], in: testData.course)) { receivers in
            XCTAssertEqual(receivers.targets, [])
            XCTAssertEqual(receivers.pupilIDsByGroup, ["7": []])
        }
    }

    func test_live_whenEverybodyInTheCourseIsOneReceiver_shouldKnowTheirNames() {
        mockCourse(guardians: [], ofPupils: ["1"])
        api.mock(
            GetCoursePeopleRequest(course: testData.course, role: .teachers),
            value: [APICoursePerson(id: "9", name: "teacher 9", login_id: nil, integration_id: nil)]
        )
        SearchRecipient.save(.make(id: "8", common_courses: ["42": ["ObserverEnrollment"]]), filter: "", in: databaseClient)
        let everybody = Recipient(ids: ["1", "9", "8"], name: "everybody", avatarURL: nil)

        XCTAssertFirstValue(FamilyInteractorLive(env: environment).receivers(for: [everybody], in: testData.course)) { receivers in
            let list = ReceiverList(of: everybody, in: receivers.targets)
            XCTAssertEqual(list?.pupils.map(\.name), ["pupil 1"])
            XCTAssertEqual(list?.teachers.map(\.name), ["teacher 9"])
            XCTAssertEqual(list?.otherGuardians.map(\.id), ["8"])
        }
    }

    func test_live_whenTheSenderIsOneOfEverybody_shouldNotWriteToThem() {
        let me = currentSession.userID
        let teachers = [me, "9"].map { APICoursePerson(id: ID($0), name: "teacher \($0)", login_id: nil, integration_id: nil) }
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .pupils), value: [testData.pupil2, testData.pupil3])
        api.mock(GetLoginRightsRequest(course: testData.course), value: .init(view_user_logins: true, read_sis: true))
        api.mock(
            GetGuardiansRequest(userID: me, course: testData.course, pupilIDs: ["2", "3"]),
            value: makeResponse([makeGuardian("4", of: ["2", "3"])])
        )
        let everybody = Recipient(ids: ["2", "3", "4", me, "9"], name: "everybody", avatarURL: nil)
        let testee = FamilyInteractorLive(env: environment)

        // WHEN there is another teacher
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .teachers), value: teachers)
        // THEN
        XCTAssertFirstValue(testee.receivers(for: [everybody], in: testData.course)) { receivers in
            XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["2", "4"], ["3", "4"], ["9"]])
            XCTAssertEqual(ReceiverList(of: everybody, in: receivers.targets)?.countText, "2 students + 1 guardian + 1 teacher")
        }

        // WHEN the sender is the only one
        let withoutOthers = Recipient(ids: ["2", "3", "4", me], name: "everybody", avatarURL: nil)
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .teachers), value: [teachers[0]])
        // THEN
        XCTAssertFirstValue(testee.receivers(for: [withoutOthers], in: testData.course)) { receivers in
            XCTAssertEqual(receivers.targets.map(\.receiverIDs), [["2", "4"], ["3", "4"]])
            XCTAssertEqual(ReceiverList(of: withoutOthers, in: receivers.targets)?.countText, "2 students + 1 guardian")
        }
    }

    func test_live_whenTheGroupCannotBeRead_shouldFail() {
        mockCourse(guardians: [], ofPupils: ["1"])
        api.mock(GetGroupUsersRequest(groupID: "7", isActiveOnly: true), error: URLError(.timedOut))

        XCTAssertFailure(FamilyInteractorLive(env: environment).receivers(for: [makeGroup(["1"]), makeRecipient("1")], in: testData.course))
    }

    // MARK: - Private helpers

    private func mockCourse(guardians: [APIGuardiansResponse.Guardian], ofPupils pupilIDs: [String]) {
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .pupils), value: [testData.pupil1, testData.pupil2])
        api.mock(GetCoursePeopleRequest(course: testData.course, role: .teachers), value: [])
        api.mock(GetLoginRightsRequest(course: testData.course), value: .init(view_user_logins: true, read_sis: true))
        api.mock(
            GetGuardiansRequest(userID: currentSession.userID, course: testData.course, pupilIDs: pupilIDs),
            value: makeResponse(guardians)
        )
    }

    private func makeGroup(_ pupilIDs: [String]) -> Recipient {
        Recipient(groupID: "7", name: "group 7", pupilIDs: pupilIDs)
    }

    private func makeReceivers(
        for recipients: [Recipient],
        guardians: [APIGuardiansResponse.Guardian],
        areLoginsKnown: Bool = true
    ) -> FamilyReceivers {
        let chosenIDs = recipients.flatMap(\.ids)
        let pupils = [testData.pupil1, testData.pupil2, testData.pupil3].filter { chosenIDs.contains($0.id.value) }
        return FamilyInteractorLive.receivers(
            for: recipients,
            pupils: pupils,
            guardians: guardians,
            teacherIDs: ["9"],
            areLoginsKnown: areLoginsKnown
        )
    }

    private func makeRecipient(_ id: String) -> Recipient {
        Recipient(id: id, name: "name \(id)", avatarURL: nil)
    }

    private func makeGuardian(_ id: String, of pupilIDs: [String]) -> APIGuardiansResponse.Guardian {
        .init(
            id: ID(id),
            name: "guardian \(id)",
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
