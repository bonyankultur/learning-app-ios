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
struct PupilFamily: Codable, Equatable {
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
    /// Teachers, and guardians who were chosen without their child.
    var others: [Recipient]
}

/// The owner's decision, in this one place: a message from a teacher to a pupil goes to the guardians too, whatever the age of the pupil.
enum GuardianRule {

    static func includesGuardians(sender: AppEnvironment.App?, context: Context?) -> Bool {
        // The guardians belong to a course. A group does not know them.
        sender == .teacher && context?.contextType == .course
    }
}
