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

/// A pupil and the own guardians. A message from a teacher goes to all of them, in a conversation of their own.
struct PupilFamily: Codable, Equatable, Identifiable {
    var id: [String] { pupil.ids }
    let pupil: Recipient
    var guardians: [Recipient]
    /// Nil if this teacher may not see it.
    let hasLogin: Bool?

    var receiverIDs: [String] { pupil.ids + guardians.flatMap(\.ids) }
    /// A child without a login reads a message only with a guardian.
    var canBeReached: Bool { !guardians.isEmpty || hasLogin != false }
    /// Whether the teacher can take the guardians away. Without them, nobody would read the message to a child without a login.
    var removal: Removal {
        switch hasLogin {
        case true: .free
        case nil: .withWarning
        default: .notPossible
        }
    }

    enum Removal {
        case free, withWarning, notPossible
    }
}

/// Who gets a message.
struct FamilyReceivers: Codable, Equatable {
    var families: [PupilFamily]
    var teachers: [Recipient]
    /// For example a guardian who was chosen without the child. Each one is alone, because they are of different families.
    var others: [Recipient]
    /// Canvas leaves a guardian out without a word if the message belongs to a group. So it belongs to the course of the group.
    var course: Context?
    /// Canvas knows no guardians there, so the pupils get the message alone.
    var isOutsideCourse = false
    /// The pupils who are in the chosen groups now. Empty if no group is chosen.
    var pupilIDsByGroup: [String: [String]] = [:]

    /// One conversation for each of these. Two families are never in the same one.
    var targets: [MessageTarget] {
        let families = families.filter(\.canBeReached)
        if families.isEmpty, others.isEmpty, teachers.isEmpty { return [] }

        var targets = families.map { MessageTarget(name: $0.pupil.displayName, receiverIDs: $0.receiverIDs, isFamily: true, course: course) }
        // A person can be chosen alone and also as one of a group.
        var seenIDs = Set<String>()
        let teacherIDs = teachers.flatMap(\.ids).filter { seenIDs.insert($0).inserted }
        if targets.count == 1, others.isEmpty {
            // The colleague belongs to a talk about one pupil. With many pupils the same message would come many times.
            targets[0].receiverIDs += teacherIDs
        } else if !teacherIDs.isEmpty {
            let name = String(localized: "Teachers", bundle: .core)
            targets.append(MessageTarget(
                name: teacherIDs.count == 1 ? teachers[0].displayName : name,
                receiverIDs: teacherIDs,
                isFamily: false,
                course: course
            ))
        }
        return targets + others.flatMap { other in
            other.ids
                .filter { seenIDs.insert($0).inserted }
                .map { MessageTarget(name: other.displayName, receiverIDs: [$0], isFamily: false, course: course) }
        }
    }
}

/// The receivers of one conversation.
struct MessageTarget: Codable, Equatable {
    /// For the person: who did not get it.
    let name: String
    var receiverIDs: [String]
    let isFamily: Bool
    var course: Context?
}

/// The owner's decision, in this one place: a message from a teacher to a pupil goes to the guardians too, whatever the age of the pupil.
enum GuardianRule {

    static func includesGuardians(sender: AppEnvironment.App?, context: Context?) -> Bool {
        sender == .teacher && (context?.contextType == .course || context?.contextType == .group)
    }
}
