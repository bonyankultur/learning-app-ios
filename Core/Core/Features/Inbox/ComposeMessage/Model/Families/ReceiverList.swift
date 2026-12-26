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

import Foundation

/// The people behind a receiver that is a group or a whole course, for the person who sends.
///
/// It reads the same targets that the message goes to. So it cannot name anybody else.
struct ReceiverList: Equatable {

    struct Person: Equatable, Identifiable {
        let id: String
        let name: String
        var guardians: [Recipient] = []
        /// Nil if this teacher may not see it.
        var hasLogin: Bool?

        var detail: String? {
            let names = guardians.map(\.displayName).joined(separator: ", ").nilIfEmpty
            let login = hasLogin == false ? String(localized: "no login of their own", bundle: .core) : nil
            return [names, login].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
        }
    }

    /// Without a login and without a guardian.
    let unreached: [Person]
    let pupils: [Person]

    // If the receiver is everybody in the course:

    let teachers: [Person]
    /// Their child does not get the message, or the school does not know it.
    let otherGuardians: [Person]
    /// The app does not know the role of these.
    let others: [Person]

    /// - parameters:
    ///   - recipient: Nil for all receivers of the message.
    ///   - unreached: Those of the message, with the groups that they are in.
    /// - returns: Nil if a name is missing, for example in a draft of an older version. A list that leaves somebody out would be wrong.
    init?(of recipient: Recipient?, in targets: [MessageTarget], unreached: [(family: PupilFamily, groupIDs: [String])] = []) {
        let isMember = { (pupilID: String, groupIDs: [String]) in
            guard let recipient else { return true }
            return recipient.groupID.map(groupIDs.contains) ?? recipient.ids.contains(pupilID)
        }

        var pupils: [Person] = []
        var teachers: [String: String] = [:]
        var guardians: [String: String] = [:]
        var others: [String: String] = [:]
        for target in targets {
            target.teachers?.forEach { teachers[$0.ids.first ?? ""] = $0.displayName }
            target.guardians?.forEach { guardians[$0.ids.first ?? ""] = $0.displayName }
            if let other = target.other { others[other.ids.first ?? ""] = other.displayName }
            guard target.isFamily, let pupilID = target.receiverIDs.first else { continue }
            guard let familyGuardians = target.guardians else { return nil }
            // One of the pupils can belong to another receiver.
            others[pupilID] = target.name
            if isMember(pupilID, target.groupIDs ?? []) {
                pupils.append(Person(id: pupilID, name: target.name, guardians: familyGuardians, hasLogin: target.hasLogin))
            }
        }

        // Of a group only the pupils get the message. Everybody in a course has teachers too, and guardians whose child is not chosen.
        let shownIDs = Set(pupils.map(\.id) + pupils.flatMap(\.guardians).flatMap(\.ids))
        let receiverIDs = Set(targets.flatMap(\.receiverIDs)).subtracting(shownIDs)
        let otherIDs = switch recipient {
        case nil: receiverIDs
        case let recipient? where recipient.groupID != nil: Set<String>()
        case let recipient?: receiverIDs.intersection(recipient.ids)
        }
        // The same person can be a teacher here and the guardian of a pupil.
        let teacherIDs = otherIDs.intersection(teachers.keys)
        let guardianIDs = otherIDs.subtracting(teacherIDs).intersection(guardians.keys)
        let restIDs = otherIDs.subtracting(teacherIDs).subtracting(guardianIDs)
        guard restIDs.isSubset(of: others.keys) else { return nil }
        let people = { (ids: Set<String>, names: [String: String]) in ids.map { Person(id: $0, name: names[$0] ?? "") }.sortedByName() }

        self.pupils = pupils.sortedByName()
        self.teachers = people(teacherIDs, teachers)
        otherGuardians = people(guardianIDs, guardians)
        self.others = people(restIDs, others)
        self.unreached = unreached
            .filter { isMember($0.family.pupil.ids.first ?? "", $0.groupIDs) }
            .map { Person(id: $0.family.pupil.ids.first ?? "", name: $0.family.pupil.displayName, hasLogin: false) }
            .sortedByName()
    }

    var isEmpty: Bool {
        [unreached, pupils, teachers, otherGuardians, others].allSatisfy(\.isEmpty)
    }

    /// A guardian of two pupils counts once.
    var countText: String {
        let guardianCount = Set(pupils.flatMap(\.guardians).flatMap(\.ids)).count + otherGuardians.count
        var parts: [String] = []
        switch pupils.count {
        // Else the line would not say that nobody gets it.
        case 0 where !unreached.isEmpty || guardianCount + teachers.count + others.count == 0:
            parts.append(String(localized: "\(0) students", bundle: .core))
        case 0: break
        case 1: parts.append(String(localized: "1 student", bundle: .core))
        default: parts.append(String(localized: "\(pupils.count) students", bundle: .core))
        }
        switch guardianCount {
        case 0: break
        case 1: parts.append(String(localized: "1 guardian", bundle: .core))
        default: parts.append(String(localized: "\(guardianCount) guardians", bundle: .core))
        }
        switch teachers.count {
        case 0: break
        case 1: parts.append(String(localized: "1 teacher", bundle: .core))
        default: parts.append(String(localized: "\(teachers.count) teachers", bundle: .core))
        }
        if parts.isEmpty { return String(localized: "\(others.count) People", bundle: .core) }
        if !others.isEmpty { parts.append(String(localized: "\(others.count) more", bundle: .core)) }
        return parts.joined(separator: " + ")
    }
}

private extension [ReceiverList.Person] {

    /// The order of the address book.
    func sortedByName() -> Self {
        sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }
}
