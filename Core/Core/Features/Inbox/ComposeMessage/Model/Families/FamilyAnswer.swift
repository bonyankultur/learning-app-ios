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

/// The owner's decision: "Reply" in a talk about one pupil goes to the pupil, the guardians and the teachers. In all other conversations it
/// goes to the writer of the message.
enum FamilyAnswer {

    /// Canvas tells a guardian nothing about other families, and nothing about the other guardian either. A talk with more people without a
    /// role than this is hardly about one pupil.
    private static let maxUnknownCount = 3

    private enum Part {
        case pupil, guardian, teacher
        /// Nobody knows whether this person belongs to the family.
        case unknown

        init(_ person: ConversationParticipant, in course: Context) {
            let roles = Set(person.commonCourses.filter { $0.courseID == course.id }.map(\.role))
            let has = { (role: Role) in roles.contains(role.rawValue) }
            self = if has(.student) {
                .pupil
            } else if has(.teacher) || has(.ta) || has(.designer) {
                .teacher
            } else if has(.observer) {
                .guardian
            } else {
                .unknown
            }
        }
    }

    /// - returns: Nil if the answer goes to the writer, as always.
    static func receivers(of message: ConversationMessage?, in conversation: Conversation, reader: AppEnvironment.App?) -> [ConversationParticipant]? {
        guard let message, let course = conversation.contextCode.flatMap({ Context(canvasContextID: $0) }), course.contextType == .course else {
            return nil
        }
        let audience = conversation.audience
        // One of them can be missing in the answer of the server. Then nobody knows who it is.
        guard audience.count == conversation.audienceIDs.count else { return nil }

        let people = audience.map { (person: $0, part: Part($0, in: course)) }
        let count = { (part: Part) in people.filter { $0.part == part }.count }

        let isOneFamily = switch reader {
        case .teacher: count(.pupil) == 1 && count(.guardian) > 0 && count(.unknown) == 0
        // A pupil sees the role of the own guardians only.
        case .student: count(.pupil) == 0 && count(.guardian) > 0 && count(.teacher) > 0 && count(.unknown) == 0
        case .parent: count(.pupil) == 1 && count(.teacher) > 0 && count(.guardian) + count(.unknown) <= maxUnknownCount
        case .horizon, nil: false
        }
        guard isOneFamily else { return nil }

        let gotIt = Set(message.participantIDs + [message.authorID])
        let hasGotIt = { (part: Part) in people.contains { $0.part == part && gotIt.contains($0.person.id) } }
        // What somebody wrote to one person alone stays between the two.
        guard reader == .student || hasGotIt(.pupil), reader == .teacher || hasGotIt(.teacher) else { return nil }

        let writer = people.first { $0.person.id == message.authorID }
        return people
            .filter { person, part in
                if person.id == message.authorID { return true }
                // The other guardian misses this answer. That is better than a person of another family who gets it.
                if reader == .parent, part == .unknown || part == .guardian { return false }
                // The app of a guardian leaves the other one out, so this one comes back here. All others see whom they leave out.
                return gotIt.contains(person.id) || writer?.part == .guardian
            }
            .map(\.person)
    }
}
