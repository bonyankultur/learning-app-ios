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

import Combine
import Core
import Foundation
import SwiftUI

struct GradeInputTextFieldCell: View {

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let title: String
    private let subtitle: String?
    private let customAccessibilityLabel: String?
    private let placeholder: String
    private let suffix: String?
    private let customAccessibilitySuffix: String?

    @Binding private var externalText: String
    @State private var input: GradeInputText

    @FocusState private var isFocused: Bool
    /// For a number with three digits.
    @ScaledMetric(relativeTo: .body) private var minFieldWidth: CGFloat = 40
    private let isSaving: CurrentValueSubject<Bool, Never>
    private let otherChoiceCount: () -> Int
    private let onEndWithoutChange: (_ text: String) -> Void

    /// - parameters:
    ///   - otherChoiceCount: Another number for each choice that the teacher makes outside the field. It takes the place of a typed text. The
    ///     field asks again when the text goes out, because it can go away together with such a choice.
    ///   - onEndWithoutChange: The text can still be one that the server does not have, after a failed save.
    init(
        title: String,
        subtitle: String?,
        customAccessibilityLabel: String? = nil,
        placeholder: String,
        suffix: String?,
        customAccessibilitySuffix: String? = nil,
        text: Binding<String>,
        isSaving: CurrentValueSubject<Bool, Never>,
        otherChoiceCount: @escaping () -> Int = { 0 },
        onEndWithoutChange: @escaping (_ text: String) -> Void = { _ in }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.customAccessibilityLabel = customAccessibilityLabel
        self.placeholder = placeholder
        self.suffix = suffix
        self.customAccessibilitySuffix = customAccessibilitySuffix
        self._externalText = text
        self.input = GradeInputText(text: text.wrappedValue)
        self.isSaving = isSaving
        self.otherChoiceCount = otherChoiceCount
        self.onEndWithoutChange = onEndWithoutChange
    }

    var body: some View {
        let labels = Group {
            Text(title)
                .textStyle(.cellLabel)
                .accessibility(hidden: true)

            if let subtitle {
                Text(subtitle)
                    .font(.regular16, lineHeight: .fit)
                    .foregroundStyle(.textDark)
                    .accessibility(hidden: true)
            }
        }

        ViewThatFits {
            HStack(alignment: .center, spacing: 8) {
                labels
                textFieldViews
            }
            VStack(alignment: .leading) {
                HStack(alignment: .center, spacing: 8) { labels }
                textFieldViews
            }
        }
        .paddingStyle(set: .standardCell)
        .contentShape(Rectangle())
        .onTapGesture {
            isFocused = true
        }
        .onChange(of: externalText) {
            // This onChange didn't trigger sometimes when it was called on `numericTextField`.
            input.savedTextDidChange(to: externalText)
        }
        .onChange(of: otherChoiceCount()) {
            input.forget(saved: externalText, choiceCount: otherChoiceCount())
        }
    }

    private func begin() -> AUI.NumericTextField.AfterUpdate {
        let text = input.text
        let saved = externalText
        let choiceCount = otherChoiceCount()
        return { input.begin(text: text, saved: saved, choiceCount: choiceCount) }
    }

    /// The page can be gone when the text goes out. The binding still belongs to the same student then.
    private func end() -> AUI.NumericTextField.AfterUpdate {
        let typed = input
        var ended = input
        let changedText = ended.end(saved: externalText)
        return { [ended] in
            input = ended
            if typed.isOlder(thanChoice: otherChoiceCount()) {
                input.forget(saved: externalText)
                return
            }
            if let changedText {
                externalText = changedText
            } else {
                onEndWithoutChange(ended.text)
            }
        }
    }

    @ViewBuilder
    private var textFieldViews: some View {
        GradeFieldLayout(minFieldWidth: minFieldWidth) {
            numericTextField
                .frame(maxWidth: .infinity, alignment: .trailing)
                .focused($isFocused)
                .accessibilityLabel(accessibilityLabel)
                .accessibilityValue(accessibilityValue)

            if let suffix {
                Text(suffix)
                    .font(.regular16, lineHeight: .fit)
                    .foregroundStyle(.textDark)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibility(hidden: true)
            }
        }
        .swapWithSpinner(onSaving: isSaving, alignment: .trailing)
        .accessibilityLabel(isSaving.value ? accessibilityLabel : nil)
    }

    private var numericTextField: some View {
        AUI.NumericTextField(
            text: $input.text,
            placeholder: placeholder,
            style: .init(
                textColor: .tintColor,
                textFont: .semibold16,
                placeholderFont: .regular16,
                textAlignment: .right
            ),
            // From the field itself. The focus of SwiftUI comes later, and not at all if the page closes or the layout changes first.
            onBeginEditing: begin,
            onEndEditing: end
        )
    }

    private var accessibilityLabel: String {
        customAccessibilityLabel
            ?? [title, subtitle].accessibilityJoined()
    }

    private var accessibilityValue: String {
        [
            "", // adding pause before `value`
            input.text.nilIfEmpty ?? placeholder,
            customAccessibilitySuffix ?? suffix
        ].accessibilityJoined()
    }
}

/// The field, and beside it what the number is out of. That goes below the field in one line if the number would have too little room. It goes
/// by the text beside the field and not by the number, and it moves the views and makes no new ones: the field must not change while a person
/// types in it.
struct GradeFieldLayout: Layout {
    let minFieldWidth: CGFloat
    private let spacing: CGFloat = 8

    func isSuffixBelow(width: CGFloat?, suffixWidth: CGFloat) -> Bool {
        width.map { $0 - spacing - suffixWidth < minFieldWidth } ?? false
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let field = subviews.first else { return .zero }
        guard subviews.count > 1 else { return field.sizeThatFits(proposal) }
        let suffix = subviews[1].sizeThatFits(.unspecified)
        if isSuffixBelow(width: proposal.width, suffixWidth: suffix.width) {
            let size = field.sizeThatFits(.init(width: proposal.width, height: nil))
            return CGSize(width: max(size.width, proposal.width ?? 0), height: size.height + suffix.height)
        }
        let size = field.sizeThatFits(.init(width: proposal.width.map { $0 - spacing - suffix.width }, height: nil))
        return CGSize(width: size.width + spacing + suffix.width, height: max(size.height, suffix.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let field = subviews.first else { return }
        guard subviews.count > 1 else {
            return field.place(at: bounds.origin, proposal: .init(bounds.size))
        }
        let suffix = subviews[1].sizeThatFits(.unspecified)
        if isSuffixBelow(width: bounds.width, suffixWidth: suffix.width) {
            field.place(at: bounds.origin, proposal: .init(width: bounds.width, height: bounds.height - suffix.height))
            subviews[1].place(
                at: CGPoint(x: bounds.maxX, y: bounds.maxY),
                anchor: .bottomTrailing,
                proposal: .init(width: bounds.width, height: suffix.height)
            )
        } else {
            field.place(
                at: CGPoint(x: bounds.minX, y: bounds.midY),
                anchor: .leading,
                proposal: .init(width: bounds.width - spacing - suffix.width, height: bounds.height)
            )
            subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .init(suffix))
        }
    }
}

extension GradeInputTextFieldCell {

    enum InputType {
        case points
        case percentage
    }

    init(
        title: String,
        inputType: InputType,
        pointsPossibleText: String,
        pointsPossibleAccessibilityText: String,
        isExcused: Bool,
        text: Binding<String>,
        isSaving: CurrentValueSubject<Bool, Never>,
        otherChoiceCount: @escaping () -> Int = { 0 },
        onEndWithoutChange: @escaping (_ text: String) -> Void = { _ in }
    ) {
        let subtitle: String? = switch inputType {
        case .points: nil
        case .percentage: "(\(pointsPossibleText))"
        }
        let a11ySubtitle: String? = switch inputType {
        case .points: nil
        case .percentage: String(localized: "\(pointsPossibleAccessibilityText) maximum", bundle: .teacher, comment: "Example: '10 points maximum'")
        }

        let placeholder = switch inputType {
        case .points: String(localized: "Write score here", bundle: .teacher)
        case .percentage: String(localized: "Write percentage here", bundle: .teacher)
        }

        let suffix: String?
        let a11ySuffix: String?
        if isExcused {
            suffix = nil
            a11ySuffix = nil
        } else {
            suffix = switch inputType {
            case .points: "/ \(pointsPossibleText)"
            case .percentage: "%"
            }
            a11ySuffix = switch inputType {
            case .points: String(localized: "out of \(pointsPossibleAccessibilityText)", bundle: .teacher, comment: "Example: 'out of 10 points'")
            case .percentage: "%"
            }
        }

        self.init(
            title: title,
            subtitle: subtitle,
            customAccessibilityLabel: [title, a11ySubtitle].accessibilityJoined(),
            placeholder: placeholder,
            suffix: suffix,
            customAccessibilitySuffix: a11ySuffix,
            text: text,
            isSaving: isSaving,
            otherChoiceCount: otherChoiceCount,
            onEndWithoutChange: onEndWithoutChange
        )
    }
}

extension ErrorAlertViewModel {

    static func invalidGrade(_ text: String) -> ErrorAlertViewModel {
        .init(
            title: String(localized: "Invalid Grade", bundle: .teacher),
            message: String(localized: "\"\(text)\" is not a valid grade.", bundle: .teacher)
        )
    }
}

#if DEBUG

#Preview {
    @Previewable @State var textEmpty: String = ""
    @Previewable @State var textLong: String = .loremIpsumMedium
    @Previewable @State var textNumber: String = "24"

    VStack {
        AUI.Divider()
        GradeInputTextFieldCell(
            title: "Label",
            subtitle: "(stuff)",
            placeholder: "Add text here",
            suffix: "The End",
            text: $textEmpty,
            isSaving: .init(false)
        )
        GradeInputTextFieldCell(
            title: "Label",
            subtitle: "Some subtitle",
            placeholder: "Add text here",
            suffix: "The End",
            text: $textLong,
            isSaving: .init(false)
        )
        GradeInputTextFieldCell(
            title: "Score",
            inputType: .points,
            pointsPossibleText: "42 pts",
            pointsPossibleAccessibilityText: "42 points",
            isExcused: false,
            text: $textNumber,
            isSaving: .init(false)
        )
        GradeInputTextFieldCell(
            title: "Grade",
            inputType: .percentage,
            pointsPossibleText: "42 pts",
            pointsPossibleAccessibilityText: "42 points",
            isExcused: false,
            text: $textNumber,
            isSaving: .init(false)
        )
        GradeInputTextFieldCell(
            title: "Grade",
            inputType: .percentage,
            pointsPossibleText: "42 pts",
            pointsPossibleAccessibilityText: "42 points",
            isExcused: false,
            text: $textNumber,
            isSaving: .init(true)
        )
    }
}

#endif
