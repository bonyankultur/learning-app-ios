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

import SwiftUI

/// The class of a small child, above the courses in the parent's list.
public struct ParentHomeroomCardView: View {

    @ObservedObject private var viewModel: ParentHomeroomCardViewModel
    @Environment(\.displayScale) private var displayScale
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let openMessage: (_ id: String) -> Void
    private let openImportantInfo: () -> Void
    private let writeToTeachers: () -> Void

    public init(
        viewModel: ParentHomeroomCardViewModel,
        openMessage: @escaping (_ id: String) -> Void,
        openImportantInfo: @escaping () -> Void,
        writeToTeachers: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.openMessage = openMessage
        self.openImportantInfo = openImportantInfo
        self.writeToTeachers = writeToTeachers
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let message = viewModel.message {
                Divider()
                row(icon: .announcementLine, title: message.title, titleFont: .bold16, subtitle: message.date) {
                    openMessage(message.id)
                }
                .identifier("ParentHomeroomCard.messageButton")
            }
            if viewModel.hasImportantInfo {
                Divider()
                row(icon: .rubricLine, title: SyllabusTabViewController.homeroomTitle, action: openImportantInfo)
                    .identifier("ParentHomeroomCard.importantInfoButton")
            }
            if !viewModel.teachers.isEmpty {
                Divider()
                teachers
            }
        }
        .padding(.horizontal, 16)
        .background(Color.backgroundLightest)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.borderMedium, lineWidth: 1 / displayScale))
        .padding(16)
        .onAppear(perform: viewModel.viewDidAppear)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(viewModel.name)
                .font(.bold17)
                .foregroundStyle(Color.textDarkest)
            if let timeAndAges = viewModel.timeAndAges {
                Text(timeAndAges)
                    .font(.regular14)
                    .foregroundStyle(Color.textDark)
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(
        icon: Image,
        title: String,
        titleFont: Font = .regular16,
        subtitle: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon
                    .scaledIcon(size: 22)
                    .foregroundStyle(Color.textDark)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(titleFont)
                        .foregroundStyle(Color.textDarkest)
                    if let subtitle {
                        Text(subtitle)
                            .font(.regular14)
                            .foregroundStyle(Color.textDark)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                AUI.DisclosureIndicator()
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var teachers: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(viewModel.teachers, id: \.ids) { teacher in
                HStack(spacing: 10) {
                    Avatar(name: teacher.displayName, url: teacher.avatarURL, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(teacher.displayName)
                            .font(.regular16)
                            .foregroundStyle(Color.textDarkest)
                        Text("Teacher", bundle: .core)
                            .font(.regular14)
                            .foregroundStyle(Color.textDark)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Button(action: writeToTeachers) {
                HStack(spacing: 8) {
                    Image.emailLine
                        .scaledIcon(size: 20)
                        .accessibilityHidden(true)
                    writeText
                        .font(.semibold16)
                }
                .foregroundStyle(Color.textDarkest)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Capsule().fill(Color.backgroundLight))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .identifier("ParentHomeroomCard.writeButton")
        }
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    private var writeText: Text {
        viewModel.teachers.count == 1
            ? Text("Write to the Teacher", bundle: .core)
            : Text("Write to the Teachers", bundle: .core)
    }
}

#if DEBUG

#Preview {
    let context = AppEnvironment.shared.globalDatabase.viewContext
    let course = Course.save(.make(name: "Class 1", syllabus_body: "Info", public_description: "Saturdays 10:00"), in: context)
    let message = ParentHomeroomCardViewModel.Message(id: "1", title: "Bring your book to the lesson", date: Date.now.shortDateTimeString)
    let teachers: [Recipient] = [
        .init(id: "1", name: "Teacher One", avatarURL: nil),
        .init(id: "2", name: "Teacher Two", avatarURL: nil)
    ]
    return ScrollView {
        ForEach([teachers, Array(teachers.prefix(1)), []], id: \.count) { teachers in
            ParentHomeroomCardView(
                viewModel: .init(course: course, message: teachers.isEmpty ? nil : message, teachers: teachers),
                openMessage: { _ in },
                openImportantInfo: {},
                writeToTeachers: {}
            )
        }
    }
}

#endif
