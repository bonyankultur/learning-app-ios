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

final class FamilyReceiversViewModelTests: CoreTestCase {

    private static let testData = (
        pupil1: Recipient(id: "1", name: "pupil 1", avatarURL: nil),
        pupil2: Recipient(id: "2", name: "pupil 2", avatarURL: nil),
        guardian4: Recipient(id: "4", name: "guardian 4", avatarURL: nil),
        guardian5: Recipient(id: "5", name: "guardian 5", avatarURL: nil)
    )
    private lazy var testData = Self.testData

    private var testee: FamilyReceiversViewModel!
    private var interactor: FamilyInteractorMock!
    private var recipients: CurrentValueSubject<[Recipient], Never>!

    override func setUp() {
        super.setUp()
        interactor = .init()
        recipients = .init([])
        testee = makeViewModel()
    }

    override func tearDown() {
        testee = nil
        interactor = nil
        recipients = nil
        super.tearDown()
    }

    // MARK: - State

    func test_state_whenThePersonIsNoTeacher_shouldBeNotNeeded() {
        testee = makeViewModel(isNeeded: false)

        recipients.send([testData.pupil1])

        XCTAssertEqual(testee.state, .notNeeded)
        XCTAssertEqual(testee.isReadyToSend, true)
        XCTAssertEqual(testee.targets, [])
        XCTAssertEqual(interactor.askCount, 0)
    }

    func test_state_shouldLetTheMessageWaitForTheGuardians() {
        // WHEN the answer is on its way
        interactor.result = nil
        recipients.send([testData.pupil1])
        // THEN
        XCTAssertEqual(testee.state, .loading)
        XCTAssertEqual(testee.isReadyToSend, false)

        // WHEN it does not come
        interactor.result = .failure(URLError(.timedOut))
        testee.retry()
        // THEN
        XCTAssertEqual(testee.state, .failed)
        XCTAssertEqual(testee.isReadyToSend, false)

        // WHEN it does
        interactor.result = .success(makeReceivers([makeFamily(guardians: [testData.guardian4], hasLogin: false)]))
        testee.retry()
        // THEN
        XCTAssertEqual(testee.state, .ready)
        XCTAssertEqual(testee.isReadyToSend, true)
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4"]])
    }

    func test_state_whenNobodyIsAPupil_shouldSendAsAlways() {
        interactor.result = .success(FamilyReceivers(families: [], teachers: [testData.guardian4], others: []))

        recipients.send([testData.guardian4])

        XCTAssertEqual(testee.state, .notNeeded)
        XCTAssertEqual(testee.isReadyToSend, true)
        XCTAssertEqual(testee.targets, [])
    }

    func test_state_whenTheGroupHasNoCourse_shouldSayThatTheGuardiansDoNotGetIt() {
        interactor.result = .success(FamilyReceivers(families: [], teachers: [], others: [testData.pupil1], isOutsideCourse: true))

        recipients.send([testData.pupil1])

        XCTAssertEqual(testee.isOutsideCourse, true)
        XCTAssertEqual(testee.hasStatus, true)
        XCTAssertEqual(testee.isReadyToSend, true)
        XCTAssertEqual(testee.targets, [])
    }

    // MARK: - Groups

    func test_state_whenAGroupHasNoPupilsAnyMore_shouldNotSendToThoseOfBefore() {
        interactor.result = .success(FamilyReceivers(families: [], teachers: [], others: [], pupilIDsByGroup: ["7": []]))

        recipients.send([makeGroup(["1", "2"])])

        XCTAssertEqual(testee.state, .ready)
        XCTAssertEqual(testee.isReadyToSend, false)
        XCTAssertEqual(testee.hasOnlyEmptyGroups, true)
        // The teacher has not pressed anything yet
        XCTAssertNil(testee.emptyGroupText)
        XCTAssertEqual(testee.hasStatus, false)
    }

    func test_emptyGroupText_shouldGoWithTheGroup() {
        interactor.result = .success(FamilyReceivers(families: [], teachers: [], others: [], pupilIDsByGroup: ["7": []]))
        recipients.send([makeGroup(["1"])])

        // WHEN
        testee.didNotSendToEmptyGroup(canHaveArrived: false)
        // THEN
        XCTAssertEqual(testee.emptyGroupText, "The message was not sent. There are no students in the group right now.")
        XCTAssertEqual(testee.hasStatus, true)

        // WHEN an earlier try got no answer
        testee.didNotSendToEmptyGroup(canHaveArrived: true)
        // THEN
        XCTAssertEqual(testee.emptyGroupText, "There are no students in the group right now.")

        // WHEN the teacher takes another receiver
        interactor.result = .success(makeReceivers([makeFamily(guardians: [])]))
        recipients.send([testData.pupil1])
        // THEN
        XCTAssertNil(testee.emptyGroupText)
    }

    func test_readAgain_shouldKeepWhatThePageShows() {
        interactor.result = .success(makeReceivers([makeFamily(guardians: [], hasLogin: false), makeFamily(testData.pupil2, guardians: [])]))
        recipients.send([testData.pupil1, testData.pupil2])
        let text = testee.unreachableText

        // WHEN the answer is on its way
        interactor.result = nil
        testee.readAgain()
        // THEN
        XCTAssertEqual(testee.state, .ready)
        XCTAssertEqual(testee.unreachableText, text)
        XCTAssertEqual(testee.isReading, true)
        XCTAssertEqual(testee.isReadyToSend, false)

        // WHEN the teacher changes the receivers in the meantime
        recipients.send([testData.pupil1])
        // THEN the old ones say nothing any more
        XCTAssertEqual(testee.state, .loading)

        // WHEN the server does not answer
        interactor.result = .failure(URLError(.timedOut))
        testee.readAgain()
        // THEN
        XCTAssertEqual(testee.state, .failed)
        XCTAssertEqual(testee.isReading, false)
    }

    func test_readAgain_shouldAnswerWhenTheNewReceiversAreThere() {
        interactor.result = .success(makeReceivers([makeFamily(guardians: [testData.guardian4])]))
        recipients.send([makeGroup(["1"])])
        var targets: [[String]]?

        // WHEN another pupil is in the group now
        interactor.result = .success(makeReceivers([makeFamily(testData.pupil2, guardians: [testData.guardian5], hasLogin: false)]))
        let reading = testee.readAgain { [testee] in targets = testee?.targets.map(\.receiverIDs) }
        // THEN
        XCTAssertEqual(targets, [["2", "5"]])
        reading.cancel()
    }

    func test_pillText_withAGroup() {
        let group = makeGroup(["1"])
        interactor.result = .success(FamilyReceivers(
            families: [makeFamily(testData.pupil2, guardians: [testData.guardian5], hasLogin: false)],
            teachers: [],
            others: [],
            pupilIDsByGroup: ["7": ["2"]]
        ))

        recipients.send([group])

        XCTAssertEqual(testee.pillText(for: group), "group 7")
        XCTAssertEqual(testee.list(of: group)?.countText, "1 student + 1 guardian")
        // One pupil in it does not make it a pupil
        XCTAssertNil(testee.family(of: makeGroup(["2"])))
        XCTAssertEqual(testee.hasGroups, true)
    }

    // MARK: - Who gets it

    func test_targets_ofOnePupil_shouldHaveTheGuardiansOnlyOfAChildWithoutALogin() {
        for (hasLogin, receiverIDs) in [(true, ["1"]), (false, ["1", "4", "5"]), (nil, ["1"])] as [(Bool?, [String])] {
            open(makeFamily(guardians: [testData.guardian4, testData.guardian5], hasLogin: hasLogin))
            testee.retry()

            XCTAssertEqual(testee.targets.map(\.receiverIDs), [receiverIDs], "\(String(describing: hasLogin))")
            XCTAssertEqual(testee.isReadyToSend, true)
            XCTAssertEqual(testee.addedGuardianIDs, [:])
        }
    }

    func test_targets_ofAllPupilsOrAGroup_shouldFollowTheRuleForEachOfThem() {
        let pupils = ["1", "2", "3"].map { Recipient(id: $0, name: "pupil \($0)", avatarURL: nil) }
        let guardian6 = Recipient(id: "6", name: "guardian 6", avatarURL: nil)
        var receivers = makeReceivers([
            makeFamily(pupils[0], guardians: [testData.guardian4], hasLogin: true),
            makeFamily(pupils[1], guardians: [testData.guardian5], hasLogin: false),
            makeFamily(pupils[2], guardians: [guardian6], hasLogin: nil)
        ])
        receivers.pupilIDsByGroup = ["7": ["1", "2", "3"]]
        interactor.result = .success(receivers)

        for recipient in [Recipient(ids: ["1", "2", "3"], name: "All Students", avatarURL: nil), makeGroup(["1", "2", "3"])] {
            recipients.send([recipient])

            XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1"], ["2", "5"], ["3"]])
            XCTAssertEqual(testee.list(of: recipient)?.countText, "3 students + 1 guardian")
        }
    }

    func test_targets_ofEverybody_shouldHaveEachFamilyTogether() {
        interactor.result = .success(makeReceivers([
            makeFamily(testData.pupil1, guardians: [testData.guardian4], hasLogin: true),
            makeFamily(testData.pupil2, guardians: [testData.guardian5], hasLogin: nil)
        ]))

        recipients.send([Recipient(ids: ["1", "2", "4", "5"], name: "All in some course", avatarURL: nil)])

        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4"], ["2", "5"]])
        XCTAssertNil(testee.unknownLoginText)
    }

    func test_targets_whenTheTeacherChoosesTheOwnGuardianToo_shouldBeOneConversation() {
        for hasLogin in [true, false, nil] {
            let guardians = [testData.guardian4, testData.guardian5]
            interactor.result = .success(makeReceivers([makeFamily(guardians: guardians, hasLogin: hasLogin)]))
            recipients.send([testData.pupil1, testData.guardian4])
            testee.retry()
            testee.openedFamily = testee.receivers?.families.first

            let receiverIDs = hasLogin == false ? ["1", "4", "5"] : ["1", "4"]
            XCTAssertEqual(testee.targets.map(\.receiverIDs), [receiverIDs])
            // The pill under "To" is the way to change that
            testee.remove(testData.guardian4)
            XCTAssertEqual(testee.targets.map(\.receiverIDs), [receiverIDs])
        }
    }

    // MARK: - Guardians that the teacher adds

    func test_add_andRemove_whenThePupilHasALogin() {
        open(makeFamily(guardians: [testData.guardian4, testData.guardian5], hasLogin: true))
        XCTAssertEqual(testee.openedFamily?.guardians, [])
        XCTAssertEqual(testee.openedFamily.map { testee.guardians(of: $0) }, [testData.guardian4, testData.guardian5])
        XCTAssertEqual(testee.isAsOpened, true)

        // WHEN
        testee.add(testData.guardian4)
        testee.add(testData.guardian4)
        // THEN
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4"]])
        XCTAssertEqual(testee.openedFamily?.guardians, [testData.guardian4])
        XCTAssertEqual(testee.addedGuardianIDs, ["1": ["4"]])
        XCTAssertEqual(testee.isAsOpened, false)
        XCTAssertEqual(testee.list(of: nil)?.pupils.first?.guardians, [testData.guardian4])

        // WHEN
        testee.remove(testData.guardian4)
        // THEN
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1"]])
        XCTAssertEqual(testee.addedGuardianIDs, [:])
        XCTAssertEqual(testee.isAsOpened, true)
    }

    func test_remove_whenThePupilHasNoLogin_shouldNotBePossible() {
        let family = makeFamily(guardians: [testData.guardian4], hasLogin: false)
        open(family)

        testee.remove(testData.guardian4)

        XCTAssertEqual(testee.canChange(testData.guardian4, of: family), false)
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4"]])
    }

    func test_addedGuardians_whenThePupilIsTakenOutAndComesBack_shouldBeForgotten() {
        let group = makeGroup(["1"])
        var receivers = makeReceivers([makeFamily(guardians: [testData.guardian4], hasLogin: true)])
        receivers.pupilIDsByGroup = ["7": ["1"]]
        interactor.result = .success(receivers)
        let addGuardian = {
            self.testee.openedFamily = self.testee.receivers?.families.first
            self.testee.add(self.testData.guardian4)
            XCTAssertEqual(self.testee.targets.map(\.receiverIDs), [["1", "4"]])
        }

        // WHEN the pupil was chosen alone
        recipients.send([testData.pupil1])
        addGuardian()
        recipients.send([])
        recipients.send([testData.pupil1])
        // THEN
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1"]])

        // WHEN the pupil is still in a chosen group, but not on the page any more
        recipients.send([testData.pupil1, group])
        addGuardian()
        recipients.send([group])
        // THEN
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1"]])

        // WHEN the group goes and comes back
        addGuardian()
        recipients.send([testData.pupil2])
        recipients.send([group])
        // THEN
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1"]])
    }

    func test_addedGuardians_whenTheGroupIsTakenOutWithoutANetwork_shouldBeForgotten() {
        let group = makeGroup(["1"])
        var receivers = makeReceivers([makeFamily(guardians: [testData.guardian4], hasLogin: true)])
        receivers.pupilIDsByGroup = ["7": ["1"]]
        interactor.result = .success(receivers)
        recipients.send([group])
        testee.openedFamily = testee.receivers?.families.first
        testee.add(testData.guardian4)

        interactor.result = .failure(URLError(.notConnectedToInternet))
        testee.retry()
        recipients.send([])
        interactor.result = .success(receivers)
        recipients.send([group])

        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1"]])
    }

    func test_addedGuardians_whenThePupilHasLeftTheGroup_shouldBeForgotten() {
        let group = makeGroup(["1"])
        var receivers = makeReceivers([makeFamily(guardians: [testData.guardian4], hasLogin: true)])
        receivers.pupilIDsByGroup = ["7": ["1"]]
        interactor.result = .success(receivers)
        recipients.send([group])
        testee.openedFamily = testee.receivers?.families.first
        testee.add(testData.guardian4)

        // WHEN the pupil leaves the group, the teacher takes it out, and chooses the pupil alone
        interactor.result = .success(FamilyReceivers(families: [], teachers: [], others: [], pupilIDsByGroup: ["7": []]))
        testee.readAgain()
        recipients.send([])
        interactor.result = .success(receivers)
        recipients.send([testData.pupil1])
        // THEN
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1"]])
    }

    func test_addedGuardians_whenAnotherReceiverChanges_shouldStay() {
        open(makeFamily(guardians: [testData.guardian4], hasLogin: true))
        testee.add(testData.guardian4)

        recipients.send([testData.pupil1, testData.pupil2])
        recipients.send([testData.pupil1])
        testee.readAgain()

        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4"]])
    }

    func test_familyWithoutGuardians_shouldBeThereOnlyIfAButtonMakesSense() {
        let hasButton = { self.testee.familyWithoutGuardians(of: self.recipients.value) != nil }

        open(makeFamily(guardians: [testData.guardian4], hasLogin: true))
        XCTAssertEqual(hasButton(), true)
        testee.add(testData.guardian4)
        XCTAssertEqual(hasButton(), false)
        testee.remove(testData.guardian4)
        XCTAssertEqual(hasButton(), true)

        for family in [
            makeFamily(guardians: [], hasLogin: true),
            makeFamily(guardians: [testData.guardian4], hasLogin: false),
            // The line about the login has a button of its own
            makeFamily(guardians: [testData.guardian4], hasLogin: nil)
        ] {
            open(family)
            testee.retry()
            XCTAssertEqual(hasButton(), false)
        }
    }

    // MARK: - Login not known

    func test_unknownLoginText_shouldAskForEachPupilAndAddOnlyTheirGuardians() {
        let pupils = ["1", "2", "3", "6", "8"].map { Recipient(id: $0, name: "pupil \($0)", avatarURL: nil) }
        let show = { (families: [PupilFamily]) in
            self.interactor.result = .success(self.makeReceivers(families))
            self.recipients.send(families.map(\.pupil))
        }
        let unknown = { (count: Int) in pupils.prefix(count).map { self.makeFamily($0, guardians: [self.testData.guardian4], hasLogin: nil) } }

        show(unknown(1))
        XCTAssertEqual(testee.unknownLoginText, "pupil 1 may not be able to read this message alone.")
        XCTAssertEqual(testee.hasStatus, true)
        XCTAssertEqual(testee.isReadyToSend, true)
        show(unknown(3))
        XCTAssertEqual(testee.unknownLoginText, "These students may not be able to read this message alone: \(PeopleNames.text(["pupil 1", "pupil 2", "pupil 3"])).")
        show(unknown(4))
        XCTAssertEqual(testee.unknownLoginText, "4 students may not be able to read this message alone.")

        // WHEN one of them has a login
        show(unknown(2) + [makeFamily(pupils[4], guardians: [testData.guardian5], hasLogin: true)])
        testee.addGuardiansOfUnknown()
        // THEN
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4"], ["2", "4"], ["8"]])
        XCTAssertNil(testee.unknownLoginText)
        XCTAssertEqual(testee.hasStatus, false)
    }

    // MARK: - Draft of before

    func test_draftOfBefore_shouldKeepTheGuardiansThatTheTeacherSaw() {
        for hasLogin in [true, false, nil] {
            let guardians = [testData.guardian4, testData.guardian5]
            interactor.result = .success(makeReceivers([makeFamily(guardians: guardians, hasLogin: hasLogin)]))
            recipients.send([])
            testee = makeViewModel(draftOfBefore: .init(recipients: [testData.pupil1], removedGuardianIDs: ["1": ["4"]]))
            recipients.send([testData.pupil1])

            XCTAssertEqual(testee.targets.map(\.receiverIDs), [hasLogin == false ? ["1", "4", "5"] : ["1", "5"]])
            XCTAssertEqual(testee.isAsOpened, true)
            XCTAssertNil(testee.draftOfBefore)
        }
    }

    func test_draftOfBefore_whenAnotherPupilIsChosenBeforeTheAnswer_shouldNotAddTheirGuardians() {
        testee = makeViewModel(draftOfBefore: .init(recipients: [testData.pupil1], removedGuardianIDs: [:]))
        interactor.result = .failure(URLError(.timedOut))
        recipients.send([testData.pupil1, testData.pupil2])
        XCTAssertNotNil(testee.draftOfBefore)

        interactor.result = .success(makeReceivers([
            makeFamily(testData.pupil1, guardians: [testData.guardian4]),
            makeFamily(testData.pupil2, guardians: [testData.guardian5])
        ]))
        testee.retry()

        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4"], ["2"]])
    }

    func test_draftOfBefore_whenAChosenGuardianIsTakenOut_shouldLoseThem() {
        let chosen = [testData.pupil1, testData.guardian4]
        testee = makeViewModel(draftOfBefore: .init(recipients: chosen, removedGuardianIDs: [:]))
        interactor.result = .success(makeReceivers([makeFamily(guardians: [testData.guardian4, testData.guardian5])]))
        recipients.send(chosen)
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4", "5"]])

        recipients.send([testData.pupil1])

        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "5"]])
    }

    func test_draftOfBefore_withAGroup_shouldKeepTheGuardiansOfItsPupils() {
        testee = makeViewModel(draftOfBefore: .init(recipients: [makeGroup(["1"])], removedGuardianIDs: [:]))
        var receivers = makeReceivers([makeFamily(guardians: [testData.guardian4])])
        receivers.pupilIDsByGroup = ["7": ["1"]]
        interactor.result = .success(receivers)

        recipients.send([makeGroup(["1"])])

        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4"]])
    }

    // MARK: - Guardians without a child

    func test_targets_ofGuardiansWithoutAPupil_shouldBeOneConversationForEach() {
        let guardians = [testData.guardian4, testData.guardian5]
        interactor.result = .success(FamilyReceivers(families: [], teachers: [], others: guardians, otherGuardianIDs: ["4", "5"]))

        // WHEN the teacher chooses two
        recipients.send(guardians)
        // THEN
        XCTAssertEqual(testee.state, .ready)
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["4"], ["5"]])
        XCTAssertEqual(testee.list(of: nil)?.countText, "2 guardians")

        // WHEN it is "all guardians"
        let all = Recipient(ids: ["4", "5"], name: "All Observers", avatarURL: nil)
        interactor.result = .success(FamilyReceivers(
            families: [], teachers: [], others: [all], names: ["4": "guardian 4", "5": "guardian 5"], otherGuardianIDs: ["4", "5"]
        ))
        recipients.send([all])
        // THEN
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["4"], ["5"]])
        XCTAssertEqual(testee.list(of: all)?.countText, "2 guardians")

        // WHEN one of them is only a teacher
        interactor.result = .success(FamilyReceivers(families: [], teachers: guardians, others: []))
        recipients.send(guardians)
        // THEN the message goes out as it always has
        XCTAssertEqual(testee.state, .notNeeded)
        XCTAssertEqual(testee.targets, [])
    }

    // MARK: - Texts

    func test_maybeUnreadText_shouldBeOnlyForGuardiansThatWereNotFound() {
        // WHEN Canvas knows one
        open(makeFamily(guardians: [testData.guardian4], hasLogin: nil))
        // THEN
        XCTAssertNil(testee.maybeUnreadText)

        // WHEN it knows none
        open(makeFamily(guardians: [], hasLogin: nil))
        testee.retry()
        // THEN
        XCTAssertEqual(testee.maybeUnreadText, "There is no guardian for pupil 1. The student may have no login of their own.")
        XCTAssertNil(testee.unknownLoginText)
        XCTAssertEqual(testee.isReadyToSend, true)
        XCTAssertEqual(testee.hasStatus, true)
    }

    func test_pillText() {
        interactor.result = .success(makeReceivers([
            makeFamily(testData.pupil1, guardians: [testData.guardian4, testData.guardian5], hasLogin: false),
            makeFamily(testData.pupil2, guardians: [testData.guardian5])
        ]))
        recipients.send([testData.pupil1, testData.pupil2])

        XCTAssertEqual(testee.pillText(for: testData.pupil1), "pupil 1 + 2 guardians")
        XCTAssertEqual(testee.pillText(for: testData.pupil2), "pupil 2")
        XCTAssertEqual(testee.pillText(for: testData.guardian4), "guardian 4")
        XCTAssertEqual(testee.pillText(for: Recipient(ids: ["1", "2"], name: "All Students", avatarURL: nil)), "All Students")
        XCTAssertNil(testee.family(of: Recipient(ids: ["1", "2"], name: "All Students", avatarURL: nil)))
    }

    func test_unreachableText_withThreeNames_shouldHaveOnlyTheirNumber() {
        let pupils = ["1", "2", "3"].map { Recipient(id: $0, name: "pupil \($0)", avatarURL: nil) }
        interactor.result = .success(makeReceivers(pupils.map { makeFamily($0, guardians: [], hasLogin: false) }))

        recipients.send(pupils)

        XCTAssertEqual(testee.unreachableText, "3 students do not get the message.")
        XCTAssertEqual(testee.hasManyUnreached, true)
        XCTAssertEqual(testee.list(of: nil)?.unreached.map(\.name), ["pupil 1", "pupil 2", "pupil 3"])
    }

    func test_list_whenTheReceiverIsNotReadYet_shouldBeNil() {
        interactor.result = .success(makeReceivers([makeFamily(guardians: [testData.guardian4])]))
        recipients.send([testData.pupil1])

        // WHEN the answer for the new receiver is on its way
        interactor.result = nil
        recipients.send([testData.pupil1, makeGroup(["2"])])
        // THEN
        XCTAssertNil(testee.list(of: makeGroup(["2"])))
    }

    func test_unreachableText() {
        // WHEN one pupil has no guardian and no login
        interactor.result = .success(makeReceivers([
            makeFamily(testData.pupil1, guardians: [], hasLogin: false),
            makeFamily(testData.pupil2, guardians: [], hasLogin: true)
        ]))
        recipients.send([testData.pupil1, testData.pupil2])
        // THEN
        XCTAssertEqual(testee.unreachableText, "There is no guardian for pupil 1. The message is not sent to the student.")
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["2"]])

        // WHEN it is so for all
        interactor.result = .success(makeReceivers([
            makeFamily(testData.pupil1, guardians: [], hasLogin: false),
            makeFamily(testData.pupil2, guardians: [], hasLogin: false)
        ]))
        testee.retry()
        // THEN
        XCTAssertEqual(testee.unreachableText, "There are no guardians for pupil 1 and pupil 2. The message is not sent to them.")
        XCTAssertEqual(testee.isReadyToSend, false)
    }

    func test_sentences_whenNameEndsWithAFullStop_shouldHaveOnlyOne() {
        let pupil = Recipient(id: "1", name: "pupil G.", avatarURL: nil)

        interactor.result = .success(makeReceivers([makeFamily(pupil, guardians: [], hasLogin: false)]))
        recipients.send([pupil])
        XCTAssertEqual(testee.unreachableText, "There is no guardian for pupil G. The message is not sent to the student.")

        interactor.result = .success(makeReceivers([makeFamily(pupil, guardians: [], hasLogin: nil)]))
        testee.retry()
        XCTAssertEqual(testee.maybeUnreadText, "There is no guardian for pupil G. The student may have no login of their own.")
    }

    // MARK: - Private helpers

    private func makeGroup(_ pupilIDs: [String]) -> Recipient {
        Recipient(groupID: "7", name: "group 7", pupilIDs: pupilIDs)
    }

    private func open(_ family: PupilFamily) {
        interactor.result = .success(makeReceivers([family]))
        recipients.send([family.pupil])
        testee.openedFamily = testee.receivers?.families.first
    }

    private func makeViewModel(isNeeded: Bool = true, draftOfBefore: FamilyReceiversViewModel.DraftOfBefore? = nil) -> FamilyReceiversViewModel {
        .init(
            interactor: interactor,
            recipients: recipients.eraseToAnyPublisher(),
            context: Just(.course("42")).eraseToAnyPublisher(),
            isNeeded: { _ in isNeeded },
            draftOfBefore: draftOfBefore,
            scheduler: .immediate
        )
    }

    private func makeFamily(
        _ pupil: Recipient = FamilyReceiversViewModelTests.testData.pupil1,
        guardians: [Recipient],
        hasLogin: Bool? = true
    ) -> PupilFamily {
        .init(pupil: pupil, guardians: guardians, hasLogin: hasLogin)
    }

    private func makeReceivers(_ families: [PupilFamily]) -> FamilyReceivers {
        .init(families: families, teachers: [], others: [])
    }
}

private final class FamilyInteractorMock: FamilyInteractor {
    /// Nil if the server has not answered yet.
    var result: Result<FamilyReceivers, Error>?
    private(set) var askCount = 0

    func receivers(for recipients: [Recipient], in course: Context) -> AnyPublisher<FamilyReceivers, Error> {
        askCount += 1
        return result?.publisher.eraseToAnyPublisher() ?? Empty(completeImmediately: false).eraseToAnyPublisher()
    }

    func logins(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Bool], Error> {
        Empty().eraseToAnyPublisher()
    }

    func guardianIDs(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Set<String>], Error> {
        Empty().eraseToAnyPublisher()
    }
}
