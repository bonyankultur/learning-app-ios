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

    @Published public private(set) var name = ""
    @Published private(set) var timeAndAges: String?
    @Published private(set) var hasImportantInfo = false
    @Published private(set) var message: Message?
    /// The teachers of the child's own group in the class.
    @Published public private(set) var teachers: [Recipient] = []
    public private(set) var studentName: String?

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

        StudentTeachersInteractor(env: env)
            .teachers(ofStudent: studentID, inCourse: courseID)
            .replaceError(with: .init(studentName: nil, teachers: []))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] result in
                self?.studentName = result.studentName
                self?.teachers = result.teachers
            }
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
}

#if DEBUG

extension ParentHomeroomCardViewModel {

    convenience init(course: Course, message: Message?, teachers: [Recipient]) {
        self.init(course: course, studentID: "1", env: PreviewEnvironment())
        self.message = message
        self.teachers = teachers
        hasAppeared = true
    }
}

#endif
