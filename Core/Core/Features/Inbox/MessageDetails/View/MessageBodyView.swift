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

/// The text and the files of a message, and under them the messages that it forwards.
struct MessageBodyView: View {
    @Environment(\.viewController) private var controller
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let model: MessageViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SelectableText(
                attributedText: model.body.toAttributedStringWithLinks(),
                font: .regular16,
                lineHeight: .fit,
                textColor: .textDarkest
            )
            .accessibilityIdentifier("MessageDetails.body")

            if model.showAttachments {
                AttachmentsView(
                    attachments: model.attachments,
                    mediaComment: model.mediaComment,
                    didSelectAttachment: model.handleFileNavigation
                )
            }

            ForEach(model.forwarded) { message in
                ForwardedMessageView(model: message)
            }
        }
        .onAppear {
            model.controller = controller
        }
        .environment(\.openURL, OpenURLAction(handler: model.handleURL))
    }
}
