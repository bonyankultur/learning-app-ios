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
import Foundation
import UIKit

/// The guardians of the pupils to whom a teacher writes: who gets the message, and what the teacher sees of them.
final class FamilyReceiversViewModel: ObservableObject {

    enum State: Equatable {
        /// Nobody of the receivers is a pupil or a guardian, or the person is no teacher.
        case notNeeded
        case loading
        case failed
        case ready
    }

    @Published private(set) var state: State = .notNeeded
    /// Also while the page keeps what it shows, see `readAgain`.
    @Published private(set) var isReading = false
    /// With only those guardians who get the message, see `GuardianRule`.
    @Published private(set) var receivers: FamilyReceivers?
    /// The names behind one pill.
    @Published var openedFamily: PupilFamily?

    /// The teacher has pressed "Send", and nobody was in the group.
    @Published private var didFindNobody = false
    /// The teacher has pressed "Send", and somebody was in the group whom the page had not shown.
    @Published private var hasGroupGrown = false
    /// The page brings the lines about the receivers into view each time that they have stopped a message.
    @Published private(set) var stopCount = 0
    /// One of the stops was for a pupil of whom nobody knows if they can read it.
    @Published private(set) var hasStoppedForUnknown = false
    /// Pupils of whom nobody knows if they can read a message. The teacher has heard of these.
    private var heardOfIDs = Set<String>()
    /// An earlier try got no answer, so "not sent" could be wrong.
    private var canHaveArrived = false

    /// Those whom the teacher has added, by the ID of the pupil. The draft keeps it.
    private(set) var addedGuardianIDs: [String: [String]]
    /// As the page has opened.
    private var openedGuardianIDs: [String: [String]]

    /// A draft from the time when all guardians got each message. The teacher saw them in it, so they stay.
    struct DraftOfBefore: Codable, Equatable {
        let recipients: [Recipient]
        /// By the ID of the pupil.
        let removedGuardianIDs: [String: [String]]
    }

    /// Nil as soon as the server has said who the guardians are.
    private(set) var draftOfBefore: DraftOfBefore?

    private var found: FamilyReceivers?
    /// The last ones that the server has named, also after a question without an answer.
    private var membersByGroup: [String: [String]] = [:]
    /// Who has a pill of the own.
    private var chosenIDs = Set<String>()
    private var askedRecipients: [Recipient] = []
    private var keepsState = false
    /// `receivers` belongs to these.
    private var foundRecipients: [Recipient] = []
    private let didTapRetry = PassthroughSubject<Void, Never>()
    private let didRead = PassthroughSubject<Void, Never>()
    private var subscriptions = Set<AnyCancellable>()

    /// - parameters:
    ///   - isNeeded: The owner's rule, see `GuardianRule`.
    init(
        interactor: FamilyInteractor,
        recipients: AnyPublisher<[Recipient], Never>,
        context: AnyPublisher<Context?, Never>,
        isNeeded: @escaping (Context?) -> Bool,
        addedGuardianIDs: [String: [String]] = [:],
        draftOfBefore: DraftOfBefore? = nil,
        scheduler: AnySchedulerOf<DispatchQueue> = .main
    ) {
        self.addedGuardianIDs = addedGuardianIDs
        openedGuardianIDs = addedGuardianIDs
        self.draftOfBefore = draftOfBefore

        recipients.removeDuplicates()
            .combineLatest(context.removeDuplicates(), didTapRetry.prepend(()))
            .map { [weak self] recipients, context, _ -> AnyPublisher<Result<FamilyReceivers, Error>?, Never> in
                self?.receiversWillChange(to: recipients)
                guard let context, !recipients.isEmpty, isNeeded(context) else { return Just(nil).eraseToAnyPublisher() }
                self?.willRead()
                return interactor
                    .receivers(for: recipients, in: context)
                    .map { Result.success($0) }
                    .catch { Just(.failure($0)) }
                    .map(Optional.some)
                    .receive(on: scheduler)
                    .eraseToAnyPublisher()
            }
            .switchToLatest()
            .sink { [weak self] result in self?.didFind(result) }
            .store(in: &subscriptions)
    }

    /// A pupil whom the teacher takes out and chooses again later comes back without the guardians, as at the first time.
    private func receiversWillChange(to recipients: [Recipient]) {
        let members = { (groupIDs: [String]) -> Set<String> in Set(groupIDs.flatMap { self.membersByGroup[$0] ?? [] }) }
        let groupIDs = recipients.compactMap(\.groupID)
        let people = Self.idsOfPeople(in: recipients)
        let leftGroupIDs = askedRecipients.compactMap(\.groupID).filter { !groupIDs.contains($0) }
        let leftIDs = Self.idsOfPeople(in: askedRecipients).subtracting(people)
            .union(members(leftGroupIDs).subtracting(members(groupIDs)).subtracting(people))
        addedGuardianIDs = addedGuardianIDs.filter { !leftIDs.contains($0.key) }

        chosenIDs = Set(recipients.flatMap(\.ids))
        if askedRecipients != recipients {
            hasGroupGrown = false
            hasStoppedForUnknown = false
            lastShown = nil
        }
        askedRecipients = recipients
    }

    /// Without the groups.
    private static func idsOfPeople(in recipients: [Recipient]) -> Set<String> {
        Set(recipients.filter { $0.groupID == nil }.flatMap(\.ids))
    }

    private func willRead() {
        isReading = true
        if !keepsState || state != .ready { state = .loading }
        keepsState = false
    }

    private func didFind(_ result: Result<FamilyReceivers, Error>?) {
        isReading = false
        keepsState = false
        switch result {
        case .success(let found):
            self.found = found
            foundRecipients = askedRecipients
            membersByGroup.merge(found.pupilIDsByGroup) { $1 }
            // Who has left the group comes back without the guardians too.
            let foundIDs = Set(found.families.flatMap(\.pupil.ids))
            addedGuardianIDs = addedGuardianIDs.filter { foundIDs.contains($0.key) }
            keepGuardiansOfDraftOfBefore(in: found)
            update()
        case .failure:
            found = nil
            receivers = nil
            state = .failed
        case nil:
            found = nil
            receivers = nil
            state = .notNeeded
        }
        didRead.send()
    }

    private func keepGuardiansOfDraftOfBefore(in found: FamilyReceivers) {
        guard let draft = draftOfBefore else { return }
        draftOfBefore = nil
        let pupilIDs = Self.idsOfPeople(in: draft.recipients)
        let groupIDs = Set(draft.recipients.compactMap(\.groupID))
        for family in found.families where !canNotChange(family) {
            guard let pupilID = family.pupil.ids.first else { continue }
            guard pupilIDs.contains(pupilID) || !groupIDs.isDisjoint(with: found.groupIDs(of: family)) else { continue }
            // A chosen one has a pill of the own, and goes with it.
            let otherIDs = chosenIDs.union(draft.removedGuardianIDs[pupilID] ?? [])
            addedGuardianIDs[pupilID] = family.guardians.flatMap(\.ids).filter { !otherIDs.contains($0) }.nilIfEmpty
        }
        openedGuardianIDs = addedGuardianIDs
    }

    private func update() {
        guard var receivers = found else { return }
        receivers.families = receivers.families.map { family in
            var family = family
            let addedIDs = addedGuardianIDs[family.pupil.ids.first ?? ""] ?? []
            family.guardians = family.guardians.filter { guardian in
                GuardianRule.getsMessage(
                    pupilHasLogin: family.hasLogin,
                    isChosen: isChosen(guardian),
                    isAdded: !Set(addedIDs).isDisjoint(with: guardian.ids)
                )
            }
            return family
        }
        self.receivers = receivers
        if let openedFamily { self.openedFamily = receivers.families.first { $0.pupil == openedFamily.pupil } }
        // A group can have lost all its pupils. Then nobody gets the message, and not those who were in it before.
        state = receivers.needsTargets ? .ready : .notNeeded
        if !hasOnlyEmptyGroups { didFindNobody = false }
        lastShown = shown
    }

    // MARK: - Outputs

    var isReadyToSend: Bool {
        if isReading { return false }
        return switch state {
        case .notNeeded: true
        case .loading, .failed: false
        case .ready: !targets.isEmpty
        }
    }

    /// Empty if the message goes out as it always has.
    var targets: [MessageTarget] {
        state == .ready ? receivers?.targets ?? [] : []
    }

    /// Whether there is a line for the teacher.
    var hasStatus: Bool {
        switch state {
        case .notNeeded: isOutsideCourse
        case .loading, .failed: true
        case .ready: unreachableText != nil || maybeUnreadText != nil || unknownLoginText != nil || emptyGroupText != nil || grownGroupText != nil
        }
    }

    /// The teacher must hear that nobody but the pupils gets it.
    var isOutsideCourse: Bool { receivers?.isOutsideCourse == true }

    /// Each family gets a conversation of its own. So the switch for separate messages has no meaning.
    var hasTargets: Bool { state == .ready }

    /// The pupils who get nothing, with the chosen groups that they are in.
    var unreached: [(family: PupilFamily, groupIDs: [String])] {
        guard let found else { return [] }
        return found.families.filter { !$0.canBeReached }.map { ($0, found.groupIDs(of: $0)) }
    }

    /// Then the line has only their number, and the list has the names.
    var hasManyUnreached: Bool { unreached.count > 2 && list(of: nil) != nil }

    /// - parameters:
    ///   - recipient: Nil for all of them.
    /// - returns: Nil if the message goes out as it always has, or if nobody has asked for this receiver yet.
    func list(of recipient: Recipient?) -> ReceiverList? {
        guard let receivers, receivers.needsTargets,
              recipient.map(foundRecipients.contains) ?? true
        else { return nil }
        return ReceiverList(of: recipient, in: receivers.targets, unreached: unreached)
    }

    /// The teacher must hear it before the message goes out.
    var unreachableText: String? {
        let names = unreached.map(\.family.pupil.displayName)
        if names.isEmpty { return nil }
        if hasManyUnreached { return String(localized: "\(names.count) students do not get the message.", bundle: .core) }
        let list = PeopleNames.text(names).withoutFullStop
        return names.count == 1
            ? String(localized: "There is no guardian for \(list). The message is not sent to the student.", bundle: .core)
            : String(localized: "There are no guardians for \(list). The message is not sent to them.", bundle: .core)
    }

    /// These get the message, but a small child cannot read it alone.
    var maybeUnreadText: String? {
        let names = (found?.families ?? []).filter { $0.guardians.isEmpty && $0.hasLogin == nil }.map(\.pupil.displayName)
        if names.isEmpty { return nil }
        let list = PeopleNames.text(names).withoutFullStop
        return names.count == 1
            ? String(localized: "There is no guardian for \(list). The student may have no login of their own.", bundle: .core)
            : String(localized: "There are no guardians for \(list). They may have no login of their own.", bundle: .core)
    }

    /// Nobody knows if they are small children, and their guardians do not get the message.
    var unknownFamilies: [PupilFamily] {
        (receivers?.families ?? []).filter { $0.hasLogin == nil && $0.guardians.isEmpty && !guardians(of: $0).isEmpty }
    }

    /// The teacher decides, and must hear it before the message goes out.
    var unknownLoginText: String? {
        let names = unknownFamilies.map(\.pupil.displayName)
        return switch names.count {
        case 0: nil
        case 1: String(localized: "\(names[0]) may not be able to read this message alone.", bundle: .core)
        // So many have all their names in the line.
        case 2...3:
            String(localized: "These students may not be able to read this message alone: \(PeopleNames.text(names).withoutFullStop).", bundle: .core)
        default: String(localized: "\(names.count) students may not be able to read this message alone.", bundle: .core)
        }
    }

    /// What the page shows of the receivers.
    struct Shown {
        let receiverIDs: Set<String>
        let unreachedIDs: Set<String>
    }

    /// After a question without an answer, the teacher still has seen the last ones.
    private var lastShown: Shown?

    var shown: Shown {
        if state == .failed, let lastShown { return lastShown }
        return Shown(
            receiverIDs: Set(targets.flatMap(\.receiverIDs)),
            unreachedIDs: Set(unreached.flatMap(\.family.pupil.ids))
        )
    }

    var grownGroupText: String? {
        hasGroupGrown ? String(localized: "The group has changed, so the message is not sent yet. See who gets it, and then send it.", bundle: .core) : nil
    }

    /// Asked at each press of the button. The message waits for one more press if the teacher has not seen who gets it, or has not heard who
    /// perhaps can not read it.
    /// - parameters:
    ///   - shown: What was there when the teacher pressed.
    /// - returns: Nil if the message can go out.
    func textBeforeSend(after shown: Shown) -> String? {
        let now = self.shown
        hasGroupGrown = hasGroups && !now.receiverIDs.isSubset(of: shown.receiverIDs)
        let unknownIDs = Set((receivers?.families ?? []).filter { $0.hasLogin == nil && $0.guardians.isEmpty }.flatMap(\.pupil.ids))
        let isNew = !unknownIDs.isSubset(of: heardOfIDs)
        heardOfIDs.formUnion(unknownIDs)
        if isNew { hasStoppedForUnknown = true }
        let texts = [
            grownGroupText,
            now.unreachedIDs != shown.unreachedIDs ? unreachableText : nil,
            isNew ? maybeUnreadText : nil,
            isNew ? unknownLoginText : nil
        ]
        let text = texts.compactMap { $0 }.joined(separator: " ").nilIfEmpty
        if text != nil { stopCount += 1 }
        return text
    }

    /// The pupil on a page with a fixed receiver, whose guardians can come along and do not yet. There, a button says so.
    func familyWithoutGuardians(of recipients: [Recipient]) -> PupilFamily? {
        guard recipients.count == 1, let family = family(of: recipients[0]), family.hasLogin == true, family.guardians.isEmpty else { return nil }
        return guardians(of: family).isEmpty ? nil : family
    }

    /// Also those who do not get the message.
    func guardians(of family: PupilFamily) -> [Recipient] {
        found?.families.first { $0.pupil == family.pupil }?.guardians ?? []
    }

    /// Whether the teacher can add this guardian to the message of the family, or take them away.
    func canChange(_ guardian: Recipient, of family: PupilFamily) -> Bool {
        // For a chosen one, the pill under "To" is the way to change that.
        !canNotChange(family) && !isChosen(guardian)
    }

    /// Without the guardians, nobody would read the message to a child without a login.
    private func canNotChange(_ family: PupilFamily) -> Bool { family.hasLogin == false }

    private func isChosen(_ guardian: Recipient) -> Bool { !chosenIDs.isDisjoint(with: guardian.ids) }

    /// The teacher has added nobody and taken nobody away since the page has opened.
    var isAsOpened: Bool { addedGuardianIDs == openedGuardianIDs }

    func family(of recipient: Recipient) -> PupilFamily? {
        guard recipient.groupID == nil, recipient.ids.count == 1 else { return nil }
        return receivers?.families.first { $0.pupil.ids == recipient.ids }
    }

    /// The first line of the pill of a receiver.
    func pillText(for recipient: Recipient) -> String {
        let count = family(of: recipient)?.guardians.count ?? 0
        return count == 0
            ? recipient.displayName
            : String(localized: "\(recipient.displayName) + \(count) guardians", bundle: .core, comment: "A student, and how many guardians")
    }

    // MARK: - Inputs

    func retry() {
        didTapRetry.send()
    }

    /// Who is in the chosen groups can change while the teacher writes.
    var hasGroups: Bool { receivers?.pupilIDsByGroup.isEmpty == false }

    /// The button to send stays active then, because only a press says why nothing goes out.
    var hasOnlyEmptyGroups: Bool {
        state == .ready && hasGroups && receivers?.families.isEmpty == true && targets.isEmpty
    }

    var emptyGroupText: String? {
        guard didFindNobody, hasOnlyEmptyGroups else { return nil }
        return canHaveArrived
            ? String(localized: "There are no students in the group right now.", bundle: .core)
            : String(localized: "The message was not sent. There are no students in the group right now.", bundle: .core)
    }

    func didNotSendToEmptyGroup(canHaveArrived: Bool) {
        self.canHaveArrived = canHaveArrived
        didFindNobody = true
        if let emptyGroupText { UIAccessibility.announce(emptyGroupText) }
    }

    /// The page keeps what it shows until the answer is there, so that nothing on it jumps.
    func readAgain() {
        keepsState = true
        didTapRetry.send()
    }

    /// - parameters:
    ///   - next: Runs when `isReadyToSend` has the answer. It does not run any more if the caller drops the returned value.
    func readAgain(then next: @escaping () -> Void) -> AnyCancellable {
        let reading = didRead.first().sink(receiveValue: next)
        readAgain()
        return reading
    }

    func add(_ guardian: Recipient) {
        guard let openedFamily, canChange(guardian, of: openedFamily) else { return }
        add([guardian], to: openedFamily)
        update()
    }

    func remove(_ guardian: Recipient) {
        guard let openedFamily, canChange(guardian, of: openedFamily), let pupilID = openedFamily.pupil.ids.first else { return }
        addedGuardianIDs[pupilID] = addedGuardianIDs[pupilID]?.filter { !guardian.ids.contains($0) }.nilIfEmpty
        update()
    }

    func addGuardiansOfUnknown() {
        unknownFamilies.forEach { add(guardians(of: $0), to: $0) }
        update()
    }

    private func add(_ guardians: [Recipient], to family: PupilFamily) {
        guard let pupilID = family.pupil.ids.first else { return }
        let addedIDs = addedGuardianIDs[pupilID] ?? []
        addedGuardianIDs[pupilID] = addedIDs + guardians.flatMap(\.ids).filter { !addedIDs.contains($0) }
    }
}
