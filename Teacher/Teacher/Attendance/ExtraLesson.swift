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
    @ObservedObject var viewModel: AttendanceViewModel
    var didOpen: () -> Void = {}
    @ViewBuilder let label: Label
    @State private var isAsking = false
    @State private var askedDay: AttendanceDay?
    @State private var asksAgain = false

    var body: some View {
        Button(action: ask) { label }
            .alert(Text("Mark attendance today?", bundle: .teacher), isPresented: $isAsking, presenting: askedDay) { day in
                Button(role: .cancel) {} label: { Text("Cancel", bundle: .teacher) }
                Button {
                    // The question can have been open over midnight.
                    if viewModel.openExtraLesson(askedOn: day) { didOpen() } else { asksAgain = true }
                } label: {
                    Text("Continue", bundle: .teacher)
                }
            } message: { day in
                Text("\(day.longTextAtTheBeginning) is not in the schedule.", bundle: .teacher)
            }
            .onChange(of: isAsking) {
                // A new question can only come when the old one has gone.
                guard !isAsking, asksAgain else { return }
                asksAgain = false
                DispatchQueue.main.async { ask() }
            }
    }

    private func ask() {
        askedDay = viewModel.today
        isAsking = true
    }
}

/// Under the calendar.
struct ExtraLessonRow: View {
    @ObservedObject var viewModel: AttendanceViewModel
    let didOpen: () -> Void
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ExtraLessonButton(viewModel: viewModel, didOpen: didOpen) {
            // The colour of a link is too weak on the ground of the bubble in dark mode. So the plus sign shows that it is a button.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "plus")
                    .font(.scaledRestrictly(.semibold16))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Extra lesson today", bundle: .teacher)
                        .font(.scaledRestrictly(.semibold16))
                    Text("\(viewModel.today.longTextAtTheBeginning) is not in the schedule", bundle: .teacher)
                        .font(.scaledRestrictly(.regular13))
                }
            }
            .foregroundStyle(Color.textDarkest)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // With a larger text the row would fill the smallest screen, and the calendar would have no room.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .identifier("Attendance.extraLessonRow")
    }
}

/// The page of a class that has not had a lesson yet.
struct BeforeFirstLessonView: View {
    let firstLesson: AttendanceDay
    @ObservedObject var viewModel: AttendanceViewModel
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
            ExtraLessonButton(viewModel: viewModel) {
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
