//
// This file is part of Canvas.
// Copyright (C) 2021-present  Instructure, Inc.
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

extension AUI {

    /// This text editor starts as a one line height component,
    /// then as text is entered it grows until its maximum height is reached.
    /// Once at maximum height it becomes scrollable.
    /// It is intended to be used when the TextEditor has a limited maximum height, such as chat bottom input field.
    /// It is NOT intended to be used when TextEditor scrolling should be disabled because its parent view itself scrolls.
    public struct ScrollableTextEditor: View {
        @Environment(\.dynamicTypeSize) var dynamicTypeSize

        @Binding private var text: String
        private let placeholder: String?
        private let font: UIFont.Name
        private let lineHeight: Typography.LineHeight
        private let textColor: UIColor
        private let lineLimit: CGFloat?
        private let minLines: CGFloat?

        @State private var textViewHeight: CGFloat = 0

        // MARK: - Init

        /// - parameters:
        ///   - minLines: How far the editor gives way if there is no room for the text, for example with a very large text and the keyboard. The
        ///     text scrolls then. It is also the height of the empty editor. Without it the text always gets its height, and can lie over the
        ///     views around it.
        public init(
            text: Binding<String>,
            placeholder: String? = nil,
            font: UIFont.Name,
            lineHeight: Typography.LineHeight = .fit,
            textColor: UIColor = .textDarkest,
            lineLimit: CGFloat? = nil,
            minLines: CGFloat? = nil
        ) {
            self._text = text
            self.placeholder = placeholder
            self.font = font
            self.lineHeight = lineHeight
            self.textColor = textColor
            self.lineLimit = lineLimit
            self.minLines = minLines
        }

        public var body: some View {
            AUI.UITextViewWrapper(text: $text, height: $textViewHeight) { textView in
                textView.isScrollEnabled = true
                textView.backgroundColor = .clear
                textView.textColor = textColor
                textView.font(.scaledNamedFont(font), lineHeight: lineHeight)
            }
            .scrollContentBackground(.hidden)
            .frame(minHeight: minHeight ?? height, idealHeight: height, maxHeight: height, alignment: .topLeading)
            .overlay(placeholderView, alignment: .topLeading)
        }

        private var height: CGFloat {
            let textHeight = max(textViewHeight, minHeight ?? 0)
            guard let lineLimit else { return textHeight }

            return min(textHeight, lineLimit * modifiedLineHeight)
        }

        private var minHeight: CGFloat? { minLines.map { $0 * modifiedLineHeight } }

        private var modifiedLineHeight: CGFloat { lineHeight.toPoints(for: .scaledNamedFont(font)) }

        @ViewBuilder
        private var placeholderView: some View {
            if let placeholder, text.isEmpty {
                Text(placeholder)
                    .foregroundStyle(.textPlaceholder)
                    .font(font, lineHeight: lineHeight)
                    // One long word in a very large text would be cut.
                    .minimumScaleFactor(minLines == nil ? 1 : 0.6)
                    .allowsHitTesting(false)
                    .accessibility(hidden: true)
            }
        }
    }
}

// MARK: - Preview

#if DEBUG

struct ScrollableTextEditor_Previews: PreviewProvider {
    static var previews: some View {
        AUI.ScrollableTextEditor(text: .constant(""), placeholder: "Placeholder", font: .regular14)
            .previewLayout(.sizeThatFits)
            .border(Color.red)

        AUI.ScrollableTextEditor(text: .constant("Placeholder"), placeholder: "Placeholder", font: .regular14)
            .previewLayout(.sizeThatFits)
            .border(Color.red)

        AUI.ScrollableTextEditor(text: .constant("1"), font: .regular14)
            .previewLayout(.sizeThatFits)
            .border(Color.red)

        AUI.ScrollableTextEditor(text: .constant("1\n2"), font: .regular14)
            .previewLayout(.sizeThatFits)
            .border(Color.red)

        AUI.ScrollableTextEditor(text: .constant("1\n2\n3"), font: .regular14, lineLimit: 2)
            .previewLayout(.sizeThatFits)
            .border(Color.red)

        AUI.ScrollableTextEditor(text: .constant("1\n2\n3\n4\n5\n6\n7\n8\n9"), font: .regular14, lineLimit: 3)
            .previewLayout(.sizeThatFits)
            .border(Color.red)
    }
}

#endif
