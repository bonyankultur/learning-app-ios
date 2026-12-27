//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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

import SwiftUI

struct ContextCardGradesView: View {
    private let grades: Grade
    private let color: Color

    private var grade: String?
    private var unpostedGrade: String?
    private var overrideGrade: String?
    private var gradeSelected = false
    private var unpostedSelected = false

    init(grades: Grade, color: Color, gradingScheme: GradingScheme, hideQunatitativeData: Bool) {
        self.grades = grades
        self.color = color

        guard grades.currentGrade != nil || grades.currentScore != nil else { return }

        grade = {
            if hideQunatitativeData {
                return grades.currentGrade ?? grades.enrollment?.convertedLetterGrade(gradingPeriodID: grades.gradingPeriodID,
                                                                                      gradingScheme: gradingScheme)
            } else {
                return grades.currentGrade ?? GradeFormatter.percent(grades.currentScore ?? 0)
            }
        }()

        if grades.unpostedCurrentGrade != nil {
            unpostedGrade = grades.unpostedCurrentGrade
        } else if let unpostedScore = grades.unpostedCurrentScore {
            if hideQunatitativeData {
                unpostedGrade = grades.enrollment?.convertedLetterGrade(scorePercentage: unpostedScore,
                                                                        gradingScheme: gradingScheme)
            } else {
                unpostedGrade = GradeFormatter.percent(unpostedScore)
            }
        }
        if unpostedGrade == grade {
            unpostedGrade = nil
        }

        if grades.overrideGrade != nil {
            overrideGrade = grades.overrideGrade
        } else if let overrideScore = grades.overrideScore {
            if hideQunatitativeData {
                overrideGrade = grades.enrollment?.convertedLetterGrade(scorePercentage: overrideScore,
                                                                        gradingScheme: gradingScheme)
            } else {
                overrideGrade = GradeFormatter.percent(overrideScore)
            }
        }

        gradeSelected = unpostedGrade == nil && overrideGrade == nil
        unpostedSelected = unpostedGrade != nil && overrideGrade == nil
    }

    var body: some View {
        if let grade = grade {
            VStack(alignment: .leading, spacing: 10) {
                Text("Grades", bundle: .core)
                    .font(.semibold14)
                    .foregroundColor(.textDark)
                HStack {
                    let title = unpostedGrade != nil
                        ? String(localized: "Grade before posting", bundle: .core)
                        : String(localized: "Current Grade", bundle: .core)
                    box(title: title, grade: grade, selectedColor: gradeSelected ? color : nil)
                        .identifier("ContextCard.currentGradeLabel")
                    if let unpostedGrade = unpostedGrade {
                        let title = String(localized: "Grade after posting", bundle: .core)
                        box(title: title, grade: unpostedGrade, selectedColor: unpostedSelected ? color : nil)
                            .identifier("ContextCard.unpostedGradeLabel")
                    }
                    if let overrideGrade = overrideGrade {
                        box(title: String(localized: "Grade Override", bundle: .core), grade: overrideGrade, selectedColor: color)
                            .identifier("ContextCard.overrideGradeLabel")
                    }
                }
            }.padding(.horizontal, 16).padding(.vertical, 8)
        }
    }

    private func box(title: String, grade: String, selectedColor: Color?) -> some View {
        ContextCardBoxView(title: Text(verbatim: grade), subTitle: Text(verbatim: title), selectedColor: selectedColor)
            .accessibilityLabel(Text(verbatim: Self.accessibilityText(title: title, grade: grade)))
    }

    /// Both are in the language of the person already. A text with two places would only find its English key.
    static func accessibilityText(title: String, grade: String) -> String { "\(title), \(grade)" }
}

#if DEBUG
struct ContextCardGradesView_Previews: PreviewProvider {
    static let env = PreviewEnvironment()
    static let context = env.globalDatabase.viewContext

    static var previews: some View {
        let grade = Grade(context: context)
        grade.currentScore = 11
        grade.overrideScore = 99
        grade.overrideGrade = "C"
        grade.unpostedCurrentScore = 33
        return SwiftUI.Group {
            ContextCardGradesView(grades: grade, color: .blue, gradingScheme: .defaultPercentageBased, hideQunatitativeData: false)
                .previewLayout(.sizeThatFits)
            ContextCardGradesView(grades: grade, color: .blue, gradingScheme: .defaultPercentageBased, hideQunatitativeData: false)
                .previewLayout(.sizeThatFits)
                .preferredColorScheme(.dark)
        }
    }
}
#endif
