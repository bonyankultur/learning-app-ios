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
import Foundation

/// Finds the guardians of the pupils to whom a teacher writes.
protocol FamilyInteractor {
    /// - returns: An error if one part of the answer is missing. Then nobody may take the others for "all".
    func receivers(for recipients: [Recipient], in course: Context) -> AnyPublisher<FamilyReceivers, Error>
}

struct FamilyInteractorLive: FamilyInteractor {
    let env: AppEnvironment

    func receivers(for recipients: [Recipient], in course: Context) -> AnyPublisher<FamilyReceivers, Error> {
        let api = env.api
        let userID = env.currentSession?.userID ?? ""
        // One of the receivers can be all pupils, or all people of the course.
        let chosenIDs = Set(recipients.flatMap(\.ids))

        return api.exhaust(GetCoursePeopleRequest(course: course, role: .pupils))
            .zip(api.exhaust(GetCoursePeopleRequest(course: course, role: .teachers)))
            .flatMap { pupils, teachers -> AnyPublisher<FamilyReceivers, Error> in
                let teacherIDs = Set(teachers.body.map(\.id.value))
                let areLoginsKnown = (pupils.body + teachers.body).showLogins
                let pupils = pupils.body.filter { chosenIDs.contains($0.id.value) }
                guard !pupils.isEmpty else {
                    return Just(Self.receivers(for: recipients, pupils: [], guardians: [], teacherIDs: teacherIDs, areLoginsKnown: false))
                        .setFailureType(to: Error.self)
                        .eraseToAnyPublisher()
                }
                return api
                    .exhaust(GetGuardiansRequest(userID: userID, course: course, pupilIDs: pupils.map(\.id.value)))
                    .map { guardians, _ in
                        Self.receivers(
                            for: recipients,
                            pupils: pupils,
                            guardians: guardians,
                            teacherIDs: teacherIDs,
                            areLoginsKnown: areLoginsKnown
                        )
                    }
                    .eraseToAnyPublisher()
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    static func receivers(
        for recipients: [Recipient],
        pupils: [APICoursePerson],
        guardians: [APIGuardiansResponse.Guardian],
        teacherIDs: Set<String>,
        areLoginsKnown: Bool
    ) -> FamilyReceivers {
        let families = pupils.map { pupil in
            PupilFamily(
                // The chosen one has the picture.
                pupil: recipients.first { $0.ids == [pupil.id.value] } ?? Recipient(id: pupil.id.value, name: pupil.name, avatarURL: nil),
                guardians: guardians
                    .filter { $0.pupilIDs.contains(pupil.id.value) }
                    .map { Recipient(id: $0.id.value, name: $0.name, avatarURL: nil) },
                hasLogin: pupil.isMarkedWithoutLogin ? false : areLoginsKnown ? pupil.login_id != nil : nil
            )
        }
        // A guardian who is chosen beside the own child gets the message of the family, and not one more.
        let familyIDs = Set(families.flatMap(\.receiverIDs))
        let part = { (isIncluded: (String) -> Bool) in
            recipients.compactMap { recipient -> Recipient? in
                let ids = recipient.ids.filter { !familyIDs.contains($0) && isIncluded($0) }
                if ids.isEmpty { return nil }
                return ids == recipient.ids ? recipient : Recipient(ids: ids, name: recipient.displayName, avatarURL: recipient.avatarURL)
            }
        }
        return FamilyReceivers(
            families: families,
            teachers: part { teacherIDs.contains($0) },
            others: part { !teacherIDs.contains($0) }
        )
    }
}
