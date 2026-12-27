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

import Core
import SwiftUI

/// For a lesson that is not in the calendar of the class. It asks first, because a mark on a wrong day is hard to find later.
struct ExtraLessonButton<Label: View>: View {
    let today: AttendanceDay
    let open: () -> Void
    @ViewBuilder let label: Label
    @State private var isAsking = false

    var body: some View {
        Button {
            isAsking = true
        } label: {
            label
        }
        .alert(Text("Mark attendance today?", bundle: .teacher), isPresented: $isAsking) {
            Button(role: .cancel) {} label: { Text("Cancel", bundle: .teacher) }
            Button(action: open) { Text("Continue", bundle: .teacher) }
        } message: {
            Text("\(today.longTextAtTheBeginning) is not in the schedule.", bundle: .teacher)
        }
    }
}

/// Under the calendar.
struct ExtraLessonRow: View {
    let today: AttendanceDay
    let open: () -> Void
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ExtraLessonButton(today: today, open: open) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Extra lesson today", bundle: .teacher)
                    .font(.semibold16)
                    .foregroundStyle(Color(Brand.shared.linkColor))
                Text("\(today.longTextAtTheBeginning) is not in the schedule", bundle: .teacher)
                    .font(.regular13)
                    .foregroundStyle(Color.textDark)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .identifier("Attendance.extraLessonRow")
    }
}

/// The page of a class that has not had a lesson yet.
struct BeforeFirstLessonView: View {
    let firstLesson: AttendanceDay
    let today: AttendanceDay
    let open: () -> Void
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // With a very large text it can be higher than the screen.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
    }

    private var content: some View {
        VStack(spacing: 8) {
            Text("The first lesson is \(firstLesson.longText)", bundle: .teacher)
                .font(.bold20)
                .foregroundStyle(Color.textDarkest)
                .accessibilityAddTraits(.isHeader)
            Text("You can mark the attendance here then.", bundle: .teacher)
                .font(.regular16)
                .foregroundStyle(Color.textDark)
            ExtraLessonButton(today: today, open: open) {
                Text("Extra lesson today", bundle: .teacher)
                    .padding(.horizontal, 32)
            }
            .buttonStyle(MainButtonStyle(kind: .pale))
            .padding(.top, 16)
            .identifier("Attendance.extraLessonButton")
        }
        .multilineTextAlignment(.center)
        .padding(16)
    }
}
