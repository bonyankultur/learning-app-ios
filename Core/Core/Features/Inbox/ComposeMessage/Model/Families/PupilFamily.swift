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

/// A pupil and the own guardians. A message from a teacher goes to those of them who get it, in a conversation of their own.
struct PupilFamily: Codable, Equatable, Identifiable {
    var id: [String] { pupil.ids }
    let pupil: Recipient
    var guardians: [Recipient]
    /// Nil if this teacher may not see it.
    let hasLogin: Bool?

    var receiverIDs: [String] { pupil.ids + guardians.flatMap(\.ids) }
    /// A child without a login reads a message only with a guardian.
    var canBeReached: Bool { !guardians.isEmpty || hasLogin != false }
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
    /// By the ID. One of the receivers can be everybody in the course, and then it has no names of its own.
    var names: [String: String] = [:]
    /// Those of `others` who are guardians in the course.
    var otherGuardianIDs = Set<String>()

    /// False if the message can go out as it always has, for example to teachers. One guardian without the child is enough for true: two of them
    /// can be of different families, and in one conversation they would see each other's names and answers.
    var needsTargets: Bool {
        !families.isEmpty || !pupilIDsByGroup.isEmpty || !otherGuardianIDs.isDisjoint(with: others.flatMap(\.ids))
    }

    /// One conversation for each of these. Two families are never in the same one.
    var targets: [MessageTarget] {
        let families = families.filter(\.canBeReached)
        if families.isEmpty, others.isEmpty, teachers.isEmpty { return [] }

        var targets = families.map { family in
            MessageTarget(
                name: family.pupil.displayName,
                receiverIDs: family.receiverIDs,
                isFamily: true,
                course: course,
                guardians: family.guardians,
                hasLogin: family.hasLogin,
                groupIDs: groupIDs(of: family)
            )
        }
        // A person can be chosen alone and also as one of a group.
        var seenIDs = Set<String>()
        let teacherIDs = teachers.flatMap(\.ids).filter { seenIDs.insert($0).inserted }
        let namedTeachers = people(teacherIDs, in: teachers)
        var otherTargets = others.flatMap { other in
            other.ids
                .filter { seenIDs.insert($0).inserted }
                .map { id in
                    let person = people([id], in: others)?.first
                    return MessageTarget(
                        name: person?.displayName ?? other.displayName,
                        receiverIDs: [id],
                        isFamily: false,
                        course: course,
                        guardians: otherGuardianIDs.contains(id) ? person.map { [$0] } : nil,
                        other: otherGuardianIDs.contains(id) ? nil : person
                    )
                }
        }
        if targets.isEmpty, otherTargets.count == 1, !teacherIDs.isEmpty, otherGuardianIDs.isDisjoint(with: teacherIDs) {
            // One guardian and the colleagues talk together. A colleague who is a guardian too can be of another family.
            otherTargets[0].receiverIDs += teacherIDs
            otherTargets[0].teachers = namedTeachers
            return otherTargets
        }
        if targets.count == 1, others.isEmpty {
            // The colleague belongs to a talk about one pupil. With many pupils the same message would come many times.
            targets[0].receiverIDs += teacherIDs
            targets[0].teachers = namedTeachers
        } else if !teacherIDs.isEmpty {
            let name = String(localized: "Teachers", bundle: .core)
            targets.append(MessageTarget(
                name: teacherIDs.count == 1 ? namedTeachers?.first?.displayName ?? teachers[0].displayName : name,
                receiverIDs: teacherIDs,
                isFamily: false,
                course: course,
                teachers: namedTeachers
            ))
        }
        return targets + otherTargets
    }

    func groupIDs(of family: PupilFamily) -> [String] {
        pupilIDsByGroup.filter { !Set($0.value).isDisjoint(with: family.pupil.ids) }.map(\.key).sorted()
    }

    /// Nil if one of them has no name.
    private func people(_ ids: [String], in recipients: [Recipient]) -> [Recipient]? {
        let people = ids.compactMap { id in
            (names[id] ?? recipients.first { $0.ids == [id] }?.displayName).map { Recipient(id: id, name: $0, avatarURL: nil) }
        }
        return people.count == ids.count ? people : nil
    }
}

/// The receivers of one conversation.
struct MessageTarget: Codable, Equatable {
    /// For the person: who did not get it.
    let name: String
    var receiverIDs: [String]
    let isFamily: Bool
    var course: Context?

    // These are only for the person who wants to see who gets it. A draft of an older version has none of them.

    /// If this is a family, the first one of `receiverIDs` is their child. Else it is a guardian who is chosen without a child.
    var guardians: [Recipient]?
    var hasLogin: Bool?
    /// The chosen groups that the pupil was in.
    var groupIDs: [String]?
    var teachers: [Recipient]?
    /// The app does not know the role of this one.
    var other: Recipient?
}

/// The owner's decision of 28 December 2026, in this one place: a message from a teacher to a pupil of 13 or older goes to the pupil alone. The
/// guardians get it only if the teacher chooses them. A younger child gets it together with the guardians, always.
///
/// The school holds no age. A child under 13 has no login of the own, and that is the sign.
enum GuardianRule {

    /// - parameters:
    ///   - hasLogin: Nil if this teacher may not see it. Then the page says so, and nobody is added in silence.
    ///   - isChosen: The guardian is one of the receivers, alone or as one of "all in the course".
    ///   - isAdded: The teacher has added this guardian behind the name of the pupil.
    static func getsMessage(pupilHasLogin hasLogin: Bool?, isChosen: Bool, isAdded: Bool) -> Bool {
        hasLogin == false || isChosen || isAdded
    }

    /// Whether the page asks for the guardians at all.
    static func includesGuardians(sender: AppEnvironment.App?, context: Context?) -> Bool {
        sender == .teacher && (context?.contextType == .course || context?.contextType == .group)
    }
}
