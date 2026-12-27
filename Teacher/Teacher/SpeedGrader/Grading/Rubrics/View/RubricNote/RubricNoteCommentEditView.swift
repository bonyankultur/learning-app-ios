//
// This file is part of Canvas.
// Copyright (C) 2025-present  Instructure, Inc.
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
import Core

struct RubricNoteCommentEditView: View {

    private let comment: String
    private let typedNote: String?
    private let typed: (String) -> Void
    private var onSendTapped: (String) -> Void

    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric private var uiScale: CGFloat = 1
    @FocusState private var isFocused: Bool
    @State private var text: String

    init(
        comment: String,
        typedNote: String? = nil,
        typed: @escaping (String) -> Void = { _ in },
        onSendTapped: @escaping (String) -> Void
    ) {
        self.comment = comment
        self.typedNote = typedNote
        self.typed = typed
        self.onSendTapped = onSendTapped
        self._text = .init(initialValue: typedNote ?? comment)
    }

    var body: some View {
        TextField(String(localized: "Note", bundle: .teacher), text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.regular14)
            .lineLimit(3)
            .padding(.leading, 13)
            .padding(.trailing, 30 * uiScale)
            .padding(.vertical, 8)
            .accessibilityLabel(Text("Rubric Note", bundle: .teacher))
            .accessibilitySortPriority(2)
            .overlay(alignment: .bottomTrailing) {
                Button(action: submitText) {
                    Image
                        .circleArrowUpSolid
                        .scaledIcon(size: 24)
                        .accessibilityLabel(Text("Send rubric note", bundle: .teacher))
                        .accessibilitySortPriority(1)
                }
                .padding(.trailing, 4)
                .padding(.bottom, 4)
                .disabled(text.isEmpty && comment.isEmpty)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.borderMedium, lineWidth: 0.5)
                    .frame(minHeight: 32)
                    .accessibilityHidden(true)
            }
            .onSubmit(submitText)
            .onChange(of: text) { typed(text) }
            .focused($isFocused)
            .onFirstAppear {
                guard comment.isNotEmpty, typedNote == nil else { return }
                isFocused = true
            }
            .accessibilityElement(children: .contain)
    }

    private func submitText() {
        defer { isFocused = false }
        guard comment.trimmed() != text.trimmed() else { return }
        onSendTapped(text.trimmed())
    }
}

#if DEBUG

struct RubricNoteCommentEditView_Previews: PreviewProvider {
    static var previews: some View {
        RubricNoteCommentEditView(comment: "Some Comment") { submitted in
            print(submitted)
        }
        .padding()
    }
}

#endif
