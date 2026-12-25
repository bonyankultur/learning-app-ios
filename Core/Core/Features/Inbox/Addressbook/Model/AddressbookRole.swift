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

/// What a person is in a course, for the list of receivers. Canvas can have more roles, and those are `other`.
enum AddressbookRole: CaseIterable {
    case teacher, student, observer, teachingAssistant, designer, other

    init(enrollmentType: String) {
        self = switch enrollmentType {
        case "TeacherEnrollment": .teacher
        case "StudentEnrollment": .student
        case "ObserverEnrollment": .observer
        case "TaEnrollment": .teachingAssistant
        case "DesignerEnrollment": .designer
        default: .other
        }
    }

    var name: String {
        switch self {
        case .teacher: String(localized: "Teachers", bundle: .core)
        case .student: String(localized: "Students", bundle: .core)
        case .observer: String(localized: "Observers", bundle: .core)
        case .teachingAssistant: String(localized: "Teaching Assistants", bundle: .core)
        case .designer: String(localized: "Course Designers", bundle: .core)
        case .other: String(localized: "Others", bundle: .core)
        }
    }

    /// Whole texts, because other languages write the name of the role in another way inside a sentence.
    var nameOfAll: String {
        switch self {
        case .teacher: String(localized: "All Teachers", bundle: .core)
        case .student: String(localized: "All Students", bundle: .core)
        case .observer: String(localized: "All Observers", bundle: .core)
        case .teachingAssistant: String(localized: "All Teaching Assistants", bundle: .core)
        case .designer: String(localized: "All Course Designers", bundle: .core)
        case .other: String(localized: "All Others", bundle: .core)
        }
    }

    /// - parameters:
    ///   - roleName: The list keeps its people by the name of the role.
    static func nameOfAll(in roleName: String) -> String {
        allCases.first { $0.name == roleName }?.nameOfAll ?? String(localized: "All in \(roleName)", bundle: .core)
    }
}
