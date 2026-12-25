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

/// The groups of a course that a teacher can choose as one receiver.
protocol GroupReceiversInteractor {
    /// - returns: Each group with its pupils. Empty for everybody but a teacher, and also if the server does not answer: the people and the roles
    /// are there all the same.
    func groups(in context: Context?) -> AnyPublisher<[Recipient], Never>
}

struct GroupReceiversInteractorLive: GroupReceiversInteractor {
    let env: AppEnvironment

    func groups(in context: Context?) -> AnyPublisher<[Recipient], Never> {
        guard let context, context.contextType == .course, env.app == .teacher else { return Just([]).eraseToAnyPublisher() }

        // The same person can be a teacher in one course and a pupil in another one.
        return ReactiveStore(useCase: GetContextPermissions(context: context, permissions: [.sendMessagesAll]), environment: env)
            .getEntities()
            .map { $0.first?.sendMessagesAll == true }
            .zip(
                ReactiveStore(useCase: GetSearchRecipients(context: context), environment: env)
                    .getEntities()
                    .map { people in Set(people.filter { $0.hasRole(.student, in: context) }.map(\.id)) }
            )
            .flatMap { isTeacher, pupilIDs in
                isTeacher ? groups(in: context, pupilIDs: pupilIDs) : Just([]).setFailureType(to: Error.self).eraseToAnyPublisher()
            }
            .replaceError(with: [])
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    private func groups(in course: Context, pupilIDs: Set<String>) -> AnyPublisher<[Recipient], Error> {
        env.api
            .exhaust(GetGroupsRequest(context: course))
            .flatMap { groups, _ in
                groups
                    .filter { !$0.concluded && $0.members_count > 0 }
                    .publisher
                    .setFailureType(to: Error.self)
                    .flatMap(maxPublishers: .max(6)) { group in
                        env.api
                            .memberIDs(ofGroup: group.id.value)
                            .map { ids in Recipient(groupID: group.id.value, name: group.name, pupilIDs: ids.filter(pupilIDs.contains)) }
                            // One group without an answer does not take the others away.
                            .catch { _ in Empty().setFailureType(to: Error.self) }
                    }
                    .collect()
            }
            .map { groups in
                groups
                    .filter { !$0.ids.isEmpty }
                    .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
            }
            .eraseToAnyPublisher()
    }
}

extension API {

    /// Those who are in the group now.
    func memberIDs(ofGroup groupID: String) -> AnyPublisher<[String], Error> {
        exhaust(GetGroupUsersRequest(groupID: groupID, isActiveOnly: true))
            .map { users, _ in users.map(\.id.value) }
            .eraseToAnyPublisher()
    }
}
