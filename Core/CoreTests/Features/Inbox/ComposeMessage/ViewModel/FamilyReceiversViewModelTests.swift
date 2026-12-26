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
        interactor.result = .success(makeReceivers([makeFamily(guardians: [testData.guardian4])]))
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
        interactor.result = .success(makeReceivers([makeFamily(testData.pupil2, guardians: [testData.guardian5])]))
        let reading = testee.readAgain { [testee] in targets = testee?.targets.map(\.receiverIDs) }
        // THEN
        XCTAssertEqual(targets, [["2", "5"]])
        reading.cancel()
    }

    func test_pillText_withAGroup() {
        let group = makeGroup(["1"])
        interactor.result = .success(FamilyReceivers(
            families: [makeFamily(testData.pupil2, guardians: [testData.guardian5])],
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

    // MARK: - Guardians

    func test_remove_whenThePupilHasALogin() {
        let family = makeFamily(guardians: [testData.guardian4, testData.guardian5], hasLogin: true)
        open(family)

        testee.removeButtonDidTap(testData.guardian4)

        XCTAssertNil(testee.guardianToConfirm)
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "5"]])
        XCTAssertEqual(testee.openedFamily?.guardians, [testData.guardian5])
        XCTAssertEqual(testee.removedGuardianIDs, ["1": ["4"]])
    }

    func test_remove_whenTheLoginIsNotKnown_shouldAskFirst() {
        open(makeFamily(guardians: [testData.guardian4], hasLogin: nil))

        // WHEN
        testee.removeButtonDidTap(testData.guardian4)
        // THEN
        XCTAssertEqual(testee.guardianToConfirm, testData.guardian4)
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4"]])

        // WHEN the teacher confirms it
        testee.remove(testData.guardian4)
        // THEN
        XCTAssertNil(testee.guardianToConfirm)
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1"]])
    }

    func test_remove_whenTheLoginIsNotKnownButAnotherGuardianIsLeft_shouldNotAsk() {
        open(makeFamily(guardians: [testData.guardian4, testData.guardian5], hasLogin: nil))

        // WHEN
        testee.removeButtonDidTap(testData.guardian4)
        // THEN
        XCTAssertNil(testee.guardianToConfirm)
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "5"]])

        // WHEN it is the last one
        testee.removeButtonDidTap(testData.guardian5)
        // THEN
        XCTAssertEqual(testee.guardianToConfirm, testData.guardian5)
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "5"]])
    }

    func test_remove_whenThePupilHasNoLogin_shouldNotBePossible() {
        // Also not by an older draft
        testee = makeViewModel(removedGuardianIDs: ["1": ["4"]])
        open(makeFamily(guardians: [testData.guardian4], hasLogin: false))

        testee.removeButtonDidTap(testData.guardian4)

        XCTAssertNil(testee.guardianToConfirm)
        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4"]])
    }

    func test_remove_whenTheGuardianIsChosenToo_shouldNotBePossible() {
        // Also not by an older draft
        testee = makeViewModel(removedGuardianIDs: ["1": ["4"]])
        interactor.result = .success(makeReceivers([makeFamily(guardians: [testData.guardian4, testData.guardian5])]))
        recipients.send([testData.pupil1, testData.guardian4])
        testee.openedFamily = testee.receivers?.families.first

        testee.removeButtonDidTap(testData.guardian4)
        testee.removeButtonDidTap(testData.guardian5)

        XCTAssertEqual(testee.targets.map(\.receiverIDs), [["1", "4"]])
    }

    // MARK: - Texts

    func test_maybeUnreadText_shouldBeOnlyForGuardiansThatWereNotFound() {
        // WHEN the teacher takes the guardian away: the question came already
        open(makeFamily(guardians: [testData.guardian4], hasLogin: nil))
        testee.remove(testData.guardian4)
        // THEN
        XCTAssertNil(testee.maybeUnreadText)
        XCTAssertEqual(testee.hasStatus, false)

        // WHEN Canvas knows none
        open(makeFamily(guardians: [], hasLogin: nil))
        testee.retry()
        // THEN
        XCTAssertEqual(testee.maybeUnreadText, "There is no guardian for pupil 1. The student may have no login of their own.")
        XCTAssertEqual(testee.isReadyToSend, true)
        XCTAssertEqual(testee.hasStatus, true)
    }

    func test_pillText() {
        interactor.result = .success(makeReceivers([
            makeFamily(testData.pupil1, guardians: [testData.guardian4, testData.guardian5]),
            makeFamily(testData.pupil2, guardians: [])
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

    func test_list_whenAGuardianIsTakenAway_shouldBeWithoutThem() {
        open(makeFamily(guardians: [testData.guardian4, testData.guardian5], hasLogin: true))

        testee.remove(testData.guardian4)

        XCTAssertEqual(testee.list(of: nil)?.pupils.first?.guardians, [testData.guardian5])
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

    private func makeViewModel(isNeeded: Bool = true, removedGuardianIDs: [String: [String]] = [:]) -> FamilyReceiversViewModel {
        .init(
            interactor: interactor,
            recipients: recipients.eraseToAnyPublisher(),
            context: Just(.course("42")).eraseToAnyPublisher(),
            isNeeded: { _ in isNeeded },
            removedGuardianIDs: removedGuardianIDs,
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

    func guardianIDs(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Set<String>], Error> {
        Empty().eraseToAnyPublisher()
    }
}
