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

/// The class of a small child, for the parent. The name and the time are known at once, the rest comes when the card shows.
/// A part that cannot load is left out: the parent still has the class, and a pull on the list tries again.
public final class ParentHomeroomCardViewModel: ObservableObject {

    struct Message: Equatable {
        let id: String
        let title: String
        let date: String?
    }

    struct Teacher: Equatable, Identifiable {
        let id: String
        let name: String
        let avatarURL: URL?
    }

    @Published public private(set) var name = ""
    @Published private(set) var timeAndAges: String?
    @Published private(set) var hasImportantInfo = false
    @Published private(set) var message: Message?
    /// The teachers of the child's own group in the class.
    @Published private(set) var teachers: [Teacher] = []
    public private(set) var studentName: String?

    /// The message goes to these people, by the id that the server gave.
    public var recipients: [Recipient] {
        teachers.map { Recipient(id: $0.id, name: $0.name, avatarURL: $0.avatarURL) }
    }

    public let courseID: String
    private let studentID: String
    private let env: AppEnvironment
    private var hasAppeared = false
    private var subscriptions = Set<AnyCancellable>()

    public init(course: Course, studentID: String, env: AppEnvironment) {
        self.courseID = course.id
        self.studentID = studentID
        self.env = env
        update(course: course)
    }

    public func update(course: Course) {
        name = course.name ?? ""
        timeAndAges = course.publicDescription?.nilIfEmpty
        hasImportantInfo = course.syllabusBody?.isEmpty == false
    }

    func viewDidAppear() {
        guard !hasAppeared else { return }
        hasAppeared = true
        load()
    }

    public func refresh() {
        // A card that was never on the screen has nothing to refresh.
        guard hasAppeared else { return }
        load()
    }

    // MARK: - Private Methods

    private func load() {
        subscriptions.removeAll()

        latestMessage()
            .replaceError(with: nil)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.message = $0 }
            .store(in: &subscriptions)

        teachersOfStudent()
            .replaceError(with: [])
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.teachers = $0 }
            .store(in: &subscriptions)
    }

    private func latestMessage() -> AnyPublisher<Message?, Error> {
        let courseContext = Context(.course, id: courseID).canvasContextID
        return env.api
            .makeRequest(GetAllAnnouncementsRequest(contextCodes: [courseContext], activeOnly: true, latestOnly: true))
            .map { response in
                response.body.first.map {
                    Message(id: $0.id.value, title: $0.title ?? "", date: $0.posted_at?.shortDateTimeString)
                }
            }
            .eraseToAnyPublisher()
    }

    /// A parent writes only to the teachers of the child's group. A group without a teacher uses all teachers of the class.
    /// A failed request is not an empty group, so it never widens the choice.
    private func teachersOfStudent() -> AnyPublisher<[Teacher], Error> {
        Publishers.Zip(enrollments(userID: studentID), teachersOfClass())
            .receive(on: DispatchQueue.main)
            .flatMap { [weak self] enrollments, teachers -> AnyPublisher<[Teacher], Error> in
                guard let self else { return Empty().eraseToAnyPublisher() }
                let enrollment = enrollments.first { $0.type == "StudentEnrollment" }
                self.studentName = enrollment?.user?.name

                guard teachers.count > 1, let groupID = enrollment?.course_section_id?.value else {
                    return Just(teachers).setFailureType(to: Error.self).eraseToAnyPublisher()
                }
                return self.teachers(teachers, inGroup: groupID)
            }
            .eraseToAnyPublisher()
    }

    /// Canvas gives a parent the teachers of the whole class, and an empty list for one group. But the parent may read the
    /// enrollment of each teacher, and that one names the group.
    private func teachers(_ teachers: [Teacher], inGroup groupID: String) -> AnyPublisher<[Teacher], Error> {
        let requests = teachers.map { teacher in
            enrollments(userID: teacher.id)
                .map { enrollments in enrollments.contains { $0.course_section_id?.value == groupID } ? teacher.id : nil }
        }
        return Publishers.MergeMany(requests)
            .compactMap { $0 }
            .collect()
            .map { idsInGroup in
                idsInGroup.isEmpty ? teachers : teachers.filter { idsInGroup.contains($0.id) }
            }
            .eraseToAnyPublisher()
    }

    private func enrollments(userID: String) -> AnyPublisher<[APIEnrollment], Error> {
        env.api
            .makeRequest(GetEnrollmentsRequest(context: Context(.course, id: courseID), userID: userID))
            .map { response in response.body.filter { $0.user_id.value == userID } }
            .eraseToAnyPublisher()
    }

    private func teachersOfClass() -> AnyPublisher<[Teacher], Error> {
        env.api
            .makeRequest(GetSearchRecipientsRequest(context: Context(.course, id: courseID), qualifier: .teachers))
            .map { response in
                response.body.map { Teacher(id: $0.id.value, name: $0.full_name ?? $0.name, avatarURL: $0.avatar_url?.rawValue) }
            }
            .eraseToAnyPublisher()
    }
}

#if DEBUG

extension ParentHomeroomCardViewModel {

    convenience init(course: Course, message: Message?, teachers: [Teacher]) {
        self.init(course: course, studentID: "1", env: PreviewEnvironment())
        self.message = message
        self.teachers = teachers
        hasAppeared = true
    }
}

#endif
