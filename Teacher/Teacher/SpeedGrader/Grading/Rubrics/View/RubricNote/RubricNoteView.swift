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

struct RubricNoteView: View {

    let comment: String?
    /// Not sent yet. The field stays open then, so that the teacher sees it.
    var typedNote: String?
    /// The saved note stands above the typed one then.
    var showsBoth = false
    var fieldID = ""
    var showField: (_ id: String, _ isKeyboardOpening: Bool) -> Void = { _, _ in }
    var typed: (String) -> Void = { _ in }
    let updated: (String) -> Void

    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isEditFieldShown: Bool = false
    @FocusState private var isEditFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Rubric Note", bundle: .teacher)
                .font(.semibold14)
                .foregroundStyle(Color.textDark)
                .accessibilityHidden(true)

            if showsBoth, typedNote != nil, let comment, comment.isNotEmpty {
                RubricNoteCommentBubbleView(comment: comment, onEdit: nil)
                    .paddingStyle(.trailing, .standard)
            }

            if let comment, comment.isNotEmpty, !isEditFieldShown, typedNote == nil {
                RubricNoteCommentBubbleView(comment: comment) {
                    isEditFieldShown = true
                }
            } else {
                RubricNoteCommentEditView(comment: comment ?? "", typedNote: typedNote, typed: typed) { newComment in
                    updated(newComment)
                    isEditFieldShown = false
                }
                .paddingStyle(.trailing, .standard)
                .focused($isEditFieldFocused)
                .onChange(of: isEditFieldFocused) { _, newValue in
                    // An empty field stays open while the teacher is in it. Else the saved note would come into its place.
                    isEditFieldShown = newValue
                    if newValue { showField(fieldID, true) }
                }
                .onHeightChange { _ in
                    if isEditFieldFocused { showField(fieldID, false) }
                }
                // Some air between the field and the keyboard.
                .padding(.bottom, 8)
                .id(fieldID)
                .padding(.bottom, -8)
            }
        }
        .padding(.top, 8)
        .padding(.leading, 16)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            AUI.Divider()
        }
    }
}

#if DEBUG

struct RubricNoteView_Previews: PreviewProvider {

    @State private static var userComment: String? = "Hello, World!"

    static var previews: some View {
        RubricNoteView(comment: userComment) { newComment in
            userComment = newComment
        }
    }
}

#endif
