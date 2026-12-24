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

/// Finds the teachers that a parent writes to: only those of the child's own group in the course.
/// A group without a teacher uses all teachers of the course. A failed request is not an empty group, so it never widens the choice.
struct StudentTeachersInteractor {

    struct Result: Equatable {
        let studentName: String?
        /// They hold the ids from the server, so a message never goes to a name.
        let teachers: [Recipient]
    }

    let env: AppEnvironment

    func teachers(ofStudent studentID: String, inCourse courseID: String) -> AnyPublisher<Result, Error> {
        let context = Context(.course, id: courseID)
        return Publishers.Zip(enrollments(userID: studentID, in: context), teachers(in: context))
            .flatMap { enrollments, teachers -> AnyPublisher<Result, Error> in
                let enrollment = enrollments.first { $0.type == "StudentEnrollment" }
                let name = enrollment?.user?.name

                guard teachers.count > 1, let groupID = enrollment?.course_section_id?.value else {
                    return Just(Result(studentName: name, teachers: teachers))
                        .setFailureType(to: Error.self)
                        .eraseToAnyPublisher()
                }
                return self.teachers(teachers, ofGroup: groupID, in: context)
                    .map { Result(studentName: name, teachers: $0) }
                    .eraseToAnyPublisher()
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    // MARK: - Private Methods

    /// Canvas gives a parent the teachers of the whole course, and an empty list for one group. But the parent may read the
    /// enrollment of each teacher, and that one names the group.
    private func teachers(_ teachers: [Recipient], ofGroup groupID: String, in context: Context) -> AnyPublisher<[Recipient], Error> {
        let requests = teachers.flatMap(\.ids).map { id in
            enrollments(userID: id, in: context)
                .map { enrollments in enrollments.contains { $0.course_section_id?.value == groupID } ? id : nil }
        }
        return Publishers.MergeMany(requests)
            .compactMap { $0 }
            .collect()
            .map { idsInGroup in
                idsInGroup.isEmpty ? teachers : teachers.filter { teacher in teacher.ids.contains(where: idsInGroup.contains) }
            }
            .eraseToAnyPublisher()
    }

    private func enrollments(userID: String, in context: Context) -> AnyPublisher<[APIEnrollment], Error> {
        env.api
            .makeRequest(GetEnrollmentsRequest(context: context, userID: userID))
            .map { response in response.body.filter { $0.user_id.value == userID } }
            .eraseToAnyPublisher()
    }

    private func teachers(in context: Context) -> AnyPublisher<[Recipient], Error> {
        env.api
            .makeRequest(GetSearchRecipientsRequest(context: context, qualifier: .teachers))
            .map { response in
                response.body.map { Recipient(id: $0.id.value, name: $0.full_name ?? $0.name, avatarURL: $0.avatar_url?.rawValue) }
            }
            .eraseToAnyPublisher()
    }
}
