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
        /// Nobody of the receivers is a pupil, or the person is no teacher.
        case notNeeded
        case loading
        case failed
        case ready
    }

    @Published private(set) var state: State = .notNeeded
    /// Also while the page keeps what it shows, see `readAgain`.
    @Published private(set) var isReading = false
    /// With only those guardians that the teacher has left in.
    @Published private(set) var receivers: FamilyReceivers?
    /// The names behind one pill.
    @Published var openedFamily: PupilFamily?
    /// The teacher wants to take the last one away, and the child can be without a login.
    @Published var guardianToConfirm: Recipient?

    /// The teacher has pressed "Send", and nobody was in the group.
    @Published private var didFindNobody = false
    /// An earlier try got no answer, so "not sent" could be wrong.
    private var canHaveArrived = false

    /// By the ID of the pupil. The draft keeps it.
    private(set) var removedGuardianIDs: [String: [String]]
    /// Pupils whose own pill the teacher has taken out, until it is known if a chosen group still has them.
    /// The draft keeps it.
    private(set) var leftPupilIDs: Set<String>

    private var found: FamilyReceivers?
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
        removedGuardianIDs: [String: [String]] = [:],
        leftPupilIDs: Set<String> = [],
        scheduler: AnySchedulerOf<DispatchQueue> = .main
    ) {
        self.removedGuardianIDs = removedGuardianIDs
        self.leftPupilIDs = leftPupilIDs

        recipients.removeDuplicates()
            .combineLatest(context.removeDuplicates(), didTapRetry.prepend(()))
            .map { [weak self] recipients, context, _ -> AnyPublisher<Result<FamilyReceivers, Error>?, Never> in
                guard let context, !recipients.isEmpty, isNeeded(context) else { return Just(nil).eraseToAnyPublisher() }
                self?.willRead()
                self?.chosenIDs = Set(recipients.flatMap(\.ids))
                self?.askedRecipients = recipients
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
            forgetRemovalsOfThoseWhoLeft(recipients: askedRecipients)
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

    private func update() {
        guard var receivers = found else { return }
        receivers.families = receivers.families.map { family in
            var family = family
            let removed = removedGuardianIDs[family.pupil.ids.first ?? ""] ?? []
            let left = family.guardians.filter { !removed.contains($0.ids.first ?? "") || removal(of: $0, in: family) == .notPossible }
            family.guardians = left
            return family
        }
        self.receivers = receivers
        if let openedFamily { self.openedFamily = receivers.families.first { $0.pupil == openedFamily.pupil } }
        // A group can have lost all its pupils. Then nobody gets the message, and not those who were in it before.
        state = receivers.families.isEmpty && receivers.pupilIDsByGroup.isEmpty ? .notNeeded : .ready
        if !hasOnlyEmptyGroups { didFindNobody = false }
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
        case .ready: unreachableText != nil || maybeUnreadText != nil || emptyGroupText != nil
        }
    }

    /// The teacher must hear that nobody but the pupils gets it.
    var isOutsideCourse: Bool { receivers?.isOutsideCourse == true }

    var hasPupils: Bool { state == .ready }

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
        guard let receivers, !receivers.families.isEmpty || !receivers.pupilIDsByGroup.isEmpty,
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

    /// Whether the teacher can take this guardian away from the message of the family.
    func removal(of guardian: Recipient, in family: PupilFamily) -> PupilFamily.Removal {
        // The teacher has chosen this one too. The pill under "To" is the way to change that.
        chosenIDs.isDisjoint(with: guardian.ids) ? family.removal : .notPossible
    }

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

    func removeButtonDidTap(_ guardian: Recipient) {
        switch openedFamily.map({ removal(of: guardian, in: $0) }) {
        case .free: remove(guardian)
        // Another guardian can still read the message.
        case .withWarning where (openedFamily?.guardians.count ?? 0) > 1: remove(guardian)
        case .withWarning: guardianToConfirm = guardian
        case .notPossible, nil: break
        }
    }

    func remove(_ guardian: Recipient) {
        guard let pupilID = openedFamily?.pupil.ids.first else { return }
        removedGuardianIDs[pupilID, default: []] += guardian.ids
        // A new choice for a pupil who has come back.
        leftPupilIDs.remove(pupilID)
        guardianToConfirm = nil
        update()
    }

    /// The teacher has taken a receiver out. A pupil who comes back later gets all guardians again, because nothing on the page would say
    /// that one is missing.
    ///
    /// A pupil who is still in a chosen group has not left, and only the server knows who is in it now. Until it has answered, nothing is
    /// forgotten: without that, a guardian could get a message that the teacher does not want them to get.
    /// - parameters:
    ///   - recipients: Those that are left.
    func receiverDidLeave(leaving recipients: [Recipient]) {
        leftPupilIDs.formUnion(Set(removedGuardianIDs.keys).subtracting(Self.idsOfPeople(in: recipients)))
        let isAnswerNew = found != nil && !isReading && foundRecipients == recipients
        if isAnswerNew || !recipients.contains(where: { $0.groupID != nil }) {
            forgetRemovalsOfThoseWhoLeft(recipients: recipients)
        }
    }

    /// Also for a pupil who has left a group since the draft was saved.
    private func forgetRemovalsOfThoseWhoLeft(recipients: [Recipient]) {
        let groups = recipients.compactMap(\.groupID).map { found?.pupilIDsByGroup[$0] }
        guard !groups.contains(nil) else { return }
        let pupilIDs = Self.idsOfPeople(in: recipients).subtracting(leftPupilIDs).union(groups.compactMap { $0 }.joined())
        removedGuardianIDs = removedGuardianIDs.filter { pupilIDs.contains($0.key) }
        leftPupilIDs = []
    }

    /// Without the groups.
    private static func idsOfPeople(in recipients: [Recipient]) -> Set<String> {
        Set(recipients.filter { $0.groupID == nil }.flatMap(\.ids))
    }
}
