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

/// The result that a teacher gave, before anything is taken away because the student was late.
public struct EnteredResult: Equatable {
    public let isExcused: Bool
    let grade: String?
    let score: Double?

    public init(_ submission: APISubmission) {
        isExcused = submission.excused == true
        grade = submission.entered_grade?.nilIfEmpty
        score = submission.entered_score
    }

    public static func == (one: Self, other: Self) -> Bool {
        if one.isExcused || other.isExcused { return one.isExcused == other.isExcused }
        return one.score == other.score && one.grade == other.grade
    }

    /// What gives a student the same result again. An empty text removes the result.
    ///
    /// The server takes a plain number as the points, for each type of grade. Only they are exact: "B+" or a rounded percent would give others.
    public func gradeToSend(gradingType: GradingType, pointsPossible: Double?) -> String {
        let points = score.map { String($0) }
        switch gradingType {
        case .points:
            return points ?? grade ?? ""
        case .percent, .letter_grade, .gpa_scale:
            // A scale can have numbers as its names. Then a number is such a name, and not the points.
            let isNameANumber = gradingType != .percent && grade.flatMap { Double($0) } != nil
            guard (pointsPossible ?? 0) > 0, !isNameANumber else { return grade ?? points ?? "" }
            return points ?? grade ?? ""
        case .pass_fail, .not_graded:
            return grade ?? points ?? ""
        }
    }
}
