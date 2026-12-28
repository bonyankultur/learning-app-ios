//
// This file is part of Canvas.
// Copyright (C) 2017-present  Instructure, Inc.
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

import Core
import SwiftUI

public enum Attendance: String, Codable {
    case present, late, absent

    var label: String {
        switch self {
        case .present: return String(localized: "Present", bundle: .teacher)
        case .late: return String(localized: "Late", bundle: .teacher)
        case .absent: return String(localized: "Absent", bundle: .teacher)
        }
    }

    var icon: Image {
        switch self {
        case .present: return .checkLine
        case .late: return .clockLine
        case .absent: return .xLine
        }
    }

    var color: Color {
        switch self {
        case .present: return .textSuccess
        case .late: return .indigo
        case .absent: return .textDanger
        }
    }

    /// For small text and the icon beside it. The purple of the system is too weak for that in dark mode before iOS 26.
    var textColor: Color {
        self == .late ? Self.lateTextColor : color
    }

    private static let lateTextColor = Color(uiColor: .getColor(
        dark: UIColor.systemIndigo.variantForDarkMode.ensureContrast(against: .backgroundLightest),
        light: UIColor.systemIndigo.variantForLightMode.ensureContrast(against: .backgroundLightest)
    ))
}

/// What a teacher can choose for a student: present, late, absent, or no mark at all.
struct AttendanceMark: Hashable {
    let attendance: Attendance?

    /// The mark after one more tap on the row.
    var next: AttendanceMark {
        switch attendance {
        case .none: AttendanceMark(attendance: .present)
        case .present: AttendanceMark(attendance: .absent)
        case .absent: AttendanceMark(attendance: .late)
        case .late: AttendanceMark(attendance: nil)
        }
    }

    /// The other marks, for the buttons behind a row. The first one stands at the edge: absent, or no mark for a student who is absent by mistake.
    var swipeOptions: [AttendanceMark] {
        let options: [Attendance?] = switch attendance {
        case .none: [.absent, .late, .present]
        case .present: [.absent, .late, nil]
        case .late: [.absent, .present, nil]
        case .absent: [nil, .late, .present]
        }
        return options.map { AttendanceMark(attendance: $0) }
    }
}

struct AttendanceGroup: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    /// The same in each group. An older server does not have it.
    var receptionPhone: String?

    enum CodingKeys: String, CodingKey {
        case id, name
        case receptionPhone = "reception_phone"
    }
}

public struct Stats: Codable {
    public var presences: Int
    public var tardies: Int
    public var absences: Int
    public var attendanceGrade: String?

    enum CodingKeys: String, CodingKey {
        case presences, tardies, absences
        case attendanceGrade = "attendance_grade"
    }
}

public struct Student: Codable {
    public var id: ID
    public var name: String
    public var sortableName: String
    public var avatarURL: URL?

    enum CodingKeys: String, CodingKey {
        case id, name
        case sortableName = "sortable_name"
        case avatarURL = "avatar_url"
    }
}

public struct Status: Codable {
    public static let dateFormatter: DateFormatter = {
        let d = DateFormatter()
        d.dateFormat = "yyyy-MM-dd"
        d.locale = Locale(identifier: "en-US")
        // Each mark goes to this day, so the year must never come from the calendar of the phone.
        d.calendar = Calendar(identifier: .gregorian)
        return d
    }()

    // such IDs
    public var id: ID? // null if no attendance is set
    public var studentID: ID
    public var teacherID: ID
    public var sectionID: ID
    public var courseID: ID

    public var student: Student?

    public var date: Date // as yyyy-mm-dd in the current timezone
    public var attendance: Attendance?

    public var stats: Stats

    // seating chart data
    public var seated: Bool
    public var row: Int?
    public var col: Int?

    enum CodingKeys: String, CodingKey {
        case id, attendance, stats, seated, row, col, student
        case studentID = "student_id"
        case teacherID = "teacher_id"
        case sectionID = "section_id"
        case courseID = "course_id"
        case date = "class_date"
    }
}
