//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

public struct RecipientPillView: View {

    /// Clearly less than the names beside it.
    static let dimmedOpacity = 0.3

    private let recipient: Recipient
    private let text: String
    private let detail: String?
    private let didTap: (() -> Void)?
    private let removeDidTap: ((Recipient) -> Void)?
    private let isRemovalDimmed: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - parameters:
    ///   - text: Nil for the name of the receiver.
    ///   - detail: A second line for a receiver of more than one person. Then nothing is cut. Empty if it comes later.
    ///   - didTap: Nil if there is nothing more to see.
    ///   - removeDidTap: Nil if the person can only read who gets the message.
    ///   - isRemovalDimmed: The page turns the button off for some time, for example while the message goes out.
    public init(
        recipient: Recipient,
        text: String? = nil,
        detail: String? = nil,
        didTap: (() -> Void)? = nil,
        isRemovalDimmed: Bool = false,
        removeDidTap: ((Recipient) -> Void)?
    ) {
        self.recipient = recipient
        self.text = text ?? recipient.displayName
        self.detail = detail
        self.didTap = didTap
        self.removeDidTap = removeDidTap
        self.isRemovalDimmed = isRemovalDimmed
    }

    public var body: some View {
        if let removeDidTap {
            Button {
                // Pill component's remove button combined with the Wrapping Hstack works only with this extra button
                didTap?()
            } label: {
                pill
            }
            .font(.regular12)
            .foregroundColor(.textDarkest)
            .accessibilityElement(children: .ignore)
            .accessibility(label: Text(accessibilityText))
            .accessibility(hint: didTap == nil && detail == nil ? Text("Double tap to remove", bundle: .core) : hintOfTap)
            .accessibilityAction {
                if let didTap {
                    didTap()
                } else if detail == nil {
                    // A group that is not read yet has its page in a moment. The same tap must not remove it now.
                    removeDidTap(recipient)
                }
            }
            .accessibilityAction(named: Text("Remove", bundle: .core)) {
                removeDidTap(recipient)
            }
        } else if let didTap {
            Button(action: didTap) { pill }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(accessibilityText))
                .accessibilityHint(hintOfTap)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { didTap() }
        } else {
            pill
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(accessibilityText))
        }
    }

    private var accessibilityText: String {
        [text, detail?.nilIfEmpty].compactMap { $0 }.joined(separator: ", ")
    }

    private var hintOfTap: Text {
        detail == nil ? Text("Shows the guardians", bundle: .core) : Text("Shows who gets the message", bundle: .core)
    }

    private var pill: some View {
        HStack(spacing: 0) {
            Avatar(name: recipient.displayName, url: recipient.avatarURL, size: 26)
                .padding(.trailing, 10)
            texts
                .padding(.trailing, 10)
                .accessibilityIdentifier("ComposeMessage.recipientPill.\(recipient.ids.first ?? "all\(recipient.displayName)")")
            if let removeDidTap {
                removeButton(removeDidTap)
                    .opacity(isRemovalDimmed ? Self.dimmedOpacity : 1)
                    .disabled(isRemovalDimmed)
                    .padding(.trailing, 10)
            }
        }
        .padding(5)
        .overlay(
            RoundedRectangle(cornerRadius: hasSeveralLines ? 20 : 100)
                .stroke(Color.textDark, lineWidth: 0.5)
        )
    }

    /// In a very large text, one line would cut the end, and that says how many guardians get the message too.
    private var hasSeveralLines: Bool { detail != nil || dynamicTypeSize.isAccessibilitySize }

    @ViewBuilder
    private var texts: some View {
        if let detail {
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(.regular14)
                    .foregroundColor(.textDarkest)
                // A space keeps the height of the line.
                Text(detail.nilIfEmpty ?? " ")
                    .font(.regular12)
                    .foregroundColor(.textDark)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(text)
                .font(.regular14)
                .foregroundColor(.textDark)
                .truncationMode(.tail)
                .lineLimit(hasSeveralLines ? nil : 1)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func removeButton(_ removeDidTap: @escaping (Recipient) -> Void) -> some View {
        Button {
            removeDidTap(recipient)
        } label: {
            Image.xLine
                .frame(width: 9, height: 9)
                .foregroundColor(.textDark)
                .padding(.horizontal, 2)
        }
    }
}

#if DEBUG

struct RecipientPillView_Previews: PreviewProvider {
    static let context = PreviewEnvironment().globalDatabase.viewContext

    static var previews: some View {
        RecipientPillView(recipient:
                .init(id: "1", name: "Student With Extremely Long FirstName and Surname To Check TextFields", avatarURL: nil), removeDidTap: { _ in })
    }
}

#endif
