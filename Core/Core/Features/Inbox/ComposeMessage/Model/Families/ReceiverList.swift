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
    /// For example the teachers, if the receiver is everybody in the course.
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
        var names: [String: String] = [:]
        for target in targets {
            guard let people = target.isFamily ? target.guardians : target.colleagues else { return nil }
            for person in people + (target.colleagues ?? []) {
                person.ids.first.map { names[$0] = person.displayName }
            }
            guard target.isFamily, let pupilID = target.receiverIDs.first else { continue }
            names[pupilID] = target.name
            if isMember(pupilID, target.groupIDs ?? []) {
                pupils.append(Person(id: pupilID, name: target.name, guardians: people, hasLogin: target.hasLogin))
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
        let others = otherIDs.compactMap { id in names[id].map { Person(id: id, name: $0) } }
        guard others.count == otherIDs.count else { return nil }

        self.pupils = pupils.sortedByName()
        self.others = others.sortedByName()
        self.unreached = unreached
            .filter { isMember($0.family.pupil.ids.first ?? "", $0.groupIDs) }
            .map { Person(id: $0.family.pupil.ids.first ?? "", name: $0.family.pupil.displayName, hasLogin: false) }
            .sortedByName()
    }

    /// A guardian of two pupils counts once.
    var countText: String {
        if pupils.isEmpty, unreached.isEmpty, !others.isEmpty { return String(localized: "\(others.count) People", bundle: .core) }

        let guardianCount = Set(pupils.flatMap(\.guardians).flatMap(\.ids)).count
        var parts = [pupils.count == 1 ? String(localized: "1 student", bundle: .core) : String(localized: "\(pupils.count) students", bundle: .core)]
        if guardianCount == 1 {
            parts.append(String(localized: "1 guardian", bundle: .core))
        } else if guardianCount > 1 {
            parts.append(String(localized: "\(guardianCount) guardians", bundle: .core))
        }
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
