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
import CoreData
import Foundation

/// Finds the guardians of the pupils to whom a teacher writes.
protocol FamilyInteractor {
    /// - returns: An error if one part of the answer is missing. Then nobody may take the others for "all".
    func receivers(for recipients: [Recipient], in context: Context) -> AnyPublisher<FamilyReceivers, Error>

    /// - returns: The guardians by the ID of the pupil.
    func guardianIDs(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Set<String>], Error>

    /// Asks nothing about guardians.
    /// - returns: By the ID of the pupil, whether they have a login. Without those of whom nobody knows it.
    func logins(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Bool], Error>
}

struct FamilyInteractorLive: FamilyInteractor {
    private static let teachingRoles = Set([Role.teacher, .ta, .designer].map(\.rawValue))

    let env: AppEnvironment

    func receivers(for recipients: [Recipient], in context: Context) -> AnyPublisher<FamilyReceivers, Error> {
        course(of: context)
            // The answer about a group comes on a queue of the network, and the address book belongs to the main one.
            .receive(on: DispatchQueue.main)
            .flatMap { course -> AnyPublisher<FamilyReceivers, Error> in
                guard let course else {
                    return Just(FamilyReceivers(families: [], teachers: [], others: recipients, isOutsideCourse: true))
                        .setFailureType(to: Error.self)
                        .eraseToAnyPublisher()
                }
                return withMembersOfNow(recipients)
                    .receive(on: DispatchQueue.main)
                    .flatMap { receivers(for: $0, inCourse: course) }
                    .eraseToAnyPublisher()
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    func guardianIDs(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Set<String>], Error> {
        env.api
            .exhaust(GetGuardiansRequest(userID: env.currentSession?.userID ?? "", course: course, pupilIDs: pupilIDs))
            .map { guardians, _ in
                pupilIDs.reduce(into: [:]) { found, pupilID in
                    found[pupilID] = Set(guardians.filter { $0.pupilIDs.contains(pupilID) }.map(\.id.value))
                }
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    func logins(ofPupils pupilIDs: [String], in course: Context) -> AnyPublisher<[String: Bool], Error> {
        env.api
            .exhaust(GetCoursePeopleRequest(course: course, role: .pupils))
            .zip(env.api.makeRequest(GetLoginRightsRequest(course: course)))
            .map { pupils, rights -> [String: Bool] in
                pupils.body.reduce(into: [:]) { logins, pupil in
                    if pupilIDs.contains(pupil.id.value) { logins[pupil.id.value] = pupil.hasLogin(rights: rights.body) }
                }
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    /// Canvas knows the guardians only in a course. A group has one, or it belongs to the whole school.
    private func course(of context: Context) -> AnyPublisher<Context?, Error> {
        guard context.contextType == .group else { return Just(context).setFailureType(to: Error.self).eraseToAnyPublisher() }
        return env.api
            .makeRequest(GetGroupRequest(id: context.id))
            .map { group, _ in group.course_id.map { Context.course($0.value) } }
            .eraseToAnyPublisher()
    }

    /// Between the choice and the send, a pupil can have left a group.
    private func withMembersOfNow(_ recipients: [Recipient]) -> AnyPublisher<[Recipient], Error> {
        let groupIDs = recipients.compactMap(\.groupID)
        guard !groupIDs.isEmpty else { return Just(recipients).setFailureType(to: Error.self).eraseToAnyPublisher() }
        return groupIDs.publisher
            .setFailureType(to: Error.self)
            .flatMap(maxPublishers: .max(6)) { groupID in env.api.memberIDs(ofGroup: groupID).map { (groupID, $0) } }
            .collect()
            .map { members in
                let members = Dictionary(members, uniquingKeysWith: { first, _ in first })
                return recipients.map { recipient in
                    guard let groupID = recipient.groupID else { return recipient }
                    return Recipient(groupID: groupID, name: recipient.displayName, pupilIDs: members[groupID] ?? [])
                }
            }
            .eraseToAnyPublisher()
    }

    private func receivers(for recipients: [Recipient], inCourse course: Context) -> AnyPublisher<FamilyReceivers, Error> {
        let api = env.api
        let userID = env.currentSession?.userID ?? ""
        // One of the receivers can be all pupils, or all people of the course.
        let chosenIDs = Set(recipients.flatMap(\.ids))
        let hasGroups = recipients.contains { $0.groupID != nil }
        let addressBook = addressBook(of: chosenIDs, in: course)
        if !hasGroups, areKnownAsNoPupils(chosenIDs, in: course) {
            let teacherIDs = Set(roles(of: chosenIDs, in: course).filter { !$0.value.isDisjoint(with: Self.teachingRoles) }.keys)
            var receivers = Self.receivers(for: recipients, pupils: [], guardians: [], teacherIDs: teacherIDs, areLoginsKnown: false, senderID: userID)
            receivers.names = addressBook.names
            receivers.otherGuardianIDs = addressBook.guardianIDs
            // Without a guardian among them, nothing changes for such a message.
            receivers.course = receivers.needsTargets ? course : nil
            return Just(receivers).setFailureType(to: Error.self).eraseToAnyPublisher()
        }

        return api.exhaust(GetCoursePeopleRequest(course: course, role: .pupils))
            .zip(
                api.exhaust(GetCoursePeopleRequest(course: course, role: .teachers)),
                api.makeRequest(GetLoginRightsRequest(course: course))
            )
            .flatMap { pupils, teachers, rights -> AnyPublisher<FamilyReceivers, Error> in
                let teacherIDs = Set(teachers.body.map(\.id.value))
                let names = teachers.body.reduce(into: addressBook.names) { $0[$1.id.value] = $1.name }
                let pupils = pupils.body.filter { chosenIDs.contains($0.id.value) }
                guard !pupils.isEmpty else {
                    var receivers = Self.receivers(for: recipients, pupils: [], guardians: [], teacherIDs: teacherIDs, areLoginsKnown: false, senderID: userID)
                    receivers.names = names
                    // The server has named all pupils and all teachers now, so everybody else is a guardian. The address book can be empty, for
                    // example with an old draft after an update of the app.
                    receivers.otherGuardianIDs = addressBook.guardianIDs.union(receivers.others.flatMap(\.ids))
                    if hasGroups || receivers.needsTargets { receivers.course = course }
                    return Just(receivers)
                        .setFailureType(to: Error.self)
                        .eraseToAnyPublisher()
                }
                return api
                    .exhaust(GetGuardiansRequest(userID: userID, course: course, pupilIDs: pupils.map(\.id.value)))
                    .tryMap { guardians, _ in
                        let pupilIDs = Set(pupils.map(\.id.value))
                        // The question was about these pupils. An answer about somebody else has lost a part.
                        guard guardians.allSatisfy({ !pupilIDs.isDisjoint(with: $0.pupilIDs) }) else { throw NSError.internalError() }
                        var receivers = Self.receivers(
                            for: recipients,
                            pupils: pupils,
                            guardians: guardians,
                            teacherIDs: teacherIDs,
                            areLoginsKnown: rights.body.areComplete,
                            senderID: userID
                        )
                        receivers.course = course
                        receivers.names = names
                        receivers.otherGuardianIDs = addressBook.guardianIDs
                        return receivers
                    }
                    .eraseToAnyPublisher()
            }
            .eraseToAnyPublisher()
    }

    private func addressBook(of ids: Set<String>, in course: Context) -> (names: [String: String], guardianIDs: Set<String>) {
        let predicate = NSPredicate(format: "%K IN %@", #keyPath(SearchRecipient.id), ids)
        let people: [SearchRecipient] = env.database.viewContext.fetch(predicate)
        return (
            names: people.reduce(into: [:]) { $0[$1.id] = $1.name },
            guardianIDs: Set(people.filter { $0.hasRole(.observer, in: course) }.map(\.id))
        )
    }

    /// The address book has the roles already. So a message to teachers or guardians does not wait for lists that it does not need.
    ///
    /// Who has a role that the app does not know can be a pupil. One question too many is right, and a guardian forgotten is not.
    private func areKnownAsNoPupils(_ ids: Set<String>, in course: Context) -> Bool {
        let roles = roles(of: ids, in: course)
        let otherRoles = Self.teachingRoles.union([Role.observer.rawValue])
        return ids.allSatisfy { id in
            roles[id].map { !$0.isEmpty && $0.isSubset(of: otherRoles) } ?? false
        }
    }

    private func roles(of ids: Set<String>, in course: Context) -> [String: Set<String>] {
        let predicate = NSPredicate(format: "%K IN %@", #keyPath(SearchRecipient.id), ids)
        let people: [SearchRecipient] = env.database.viewContext.fetch(predicate)
        return people.reduce(into: [:]) { roles, person in
            roles[person.id, default: []].formUnion(person.commonCourses.filter { $0.courseID == course.id }.map(\.role))
        }
    }

    static func receivers(
        for recipients: [Recipient],
        pupils: [APICoursePerson],
        guardians: [APIGuardiansResponse.Guardian],
        teacherIDs: Set<String>,
        areLoginsKnown: Bool,
        senderID: String? = nil
    ) -> FamilyReceivers {
        let families = pupils.map { pupil in
            PupilFamily(
                // The chosen one has the picture.
                pupil: recipients.first { $0.groupID == nil && $0.ids == [pupil.id.value] } ?? Recipient(id: pupil.id.value, name: pupil.name, avatarURL: nil),
                guardians: guardians
                    .filter { $0.pupilIDs.contains(pupil.id.value) }
                    .map { Recipient(id: $0.id.value, name: $0.name, avatarURL: nil) },
                hasLogin: pupil.hasLogin(rights: .init(view_user_logins: areLoginsKnown, read_sis: areLoginsKnown))
            )
        }
        // A guardian who is chosen beside the own child gets the message of the family, and not one more.
        let familyIDs = Set(families.flatMap(\.receiverIDs))
        let part = { (isIncluded: (String) -> Bool) in
            // Of a group, only the pupils of the course get the message.
            recipients.filter { $0.groupID == nil }.compactMap { recipient -> Recipient? in
                // "Everybody in the course" has the sender too. The teachers get a message of their own, and to the sender alone Canvas would
                // make one more conversation.
                let ids = recipient.ids.filter { !familyIDs.contains($0) && $0 != senderID && isIncluded($0) }
                if ids.isEmpty { return nil }
                return ids == recipient.ids ? recipient : Recipient(ids: ids, name: recipient.displayName, avatarURL: recipient.avatarURL)
            }
        }
        let pupilIDs = Set(pupils.map(\.id.value))
        let groups = recipients.compactMap { recipient in recipient.groupID.map { ($0, recipient.ids.filter(pupilIDs.contains)) } }
        return FamilyReceivers(
            families: families,
            teachers: part { teacherIDs.contains($0) },
            others: part { !teacherIDs.contains($0) },
            pupilIDsByGroup: Dictionary(groups, uniquingKeysWith: { first, _ in first })
        )
    }
}
