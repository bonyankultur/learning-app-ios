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

/// A message of another conversation inside the message that forwards it. It can forward messages itself.
struct ForwardedMessageView: View {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let model: MessageViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            origin
                .font(.regular14)
                .foregroundStyle(Color.textDark)
                .lineLimit(2)
                .accessibilityLabel(accessibilityOrigin)
                .accessibilityValue(model.date)
                .accessibilityIdentifier("MessageDetails.forwardedFrom")

            MessageBodyView(model: model)
        }
        .padding(.leading, 14)
        .overlay(alignment: .leading) {
            Color.borderMedium
                .frame(width: 2)
        }
        .accessibilityElement(children: .contain)
    }

    /// Canvas leaves out the name of an author that the person may not see.
    private var origin: Text {
        model.author.isEmpty
            ? Text(model.date)
            : Text("From \(Text(model.author).font(.semibold14)) · \(model.date)", bundle: .core)
    }

    private var accessibilityOrigin: Text {
        model.author.isEmpty
            ? Text("[Forwarded message]", bundle: .core)
            : Text("Forwarded from \(model.author)", bundle: .core)
    }
}

#if DEBUG

#Preview {
    let env = PreviewEnvironment()
    let context = env.globalDatabase.viewContext
    let message = ConversationMessage.make(id: "1", body: AUI.PreviewData.loremIpsumLong, in: context)
    message.forwarded = [.make(id: "2", body: AUI.PreviewData.loremIpsumLong, in: context)]

    return ForwardedMessageView(
        model: MessageViewModel(forwarded: message, userMap: [:], router: env.router)
    )
    .padding()
}

#endif
