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

/// The text and the files of one message in a talk.
struct TalkBubbleView: View {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.viewController) private var controller

    let message: MessageViewModel
    let isOwn: Bool
    /// The server does not have it yet.
    var isPale = false

    var body: some View {
        VStack(alignment: isOwn ? .trailing : .leading, spacing: 6) {
            if hasText || !message.forwarded.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if hasText { text(of: message) }
                    ForEach(message.forwarded) { forwarded($0) }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(background)
            }
            ForEach(message.attachments, id: \.self) { file in
                fileButton(file.shownName, icon: file.isAudio ? .playSolid : Image(uiImage: file.icon), url: file.url)
            }
            if let media = message.mediaComment {
                fileButton(media.displayName ?? String(localized: "Play", bundle: .core), icon: .playSolid, url: media.url)
            }
        }
        .opacity(isPale ? 0.55 : 1)
        .onAppear {
            message.controller = controller
        }
        .environment(\.openURL, OpenURLAction(handler: message.handleURL))
    }

    /// Canvas needs a text for each message, so the app writes one for a file alone. The bubble of the file says it already.
    private var hasText: Bool {
        let text = message.body.trimmed()
        return !text.isEmpty && !(message.showAttachments && text == String(localized: "[Attached file]", bundle: .core))
    }

    // The school's colour in dark too. There the button is lighter, to stand out from a dark page, and white text on that is hard to read.
    private var ownGround: Color { Color(Brand.shared.buttonPrimaryBackground.variantForLightMode) }
    private var ownText: Color { Color(Brand.shared.buttonPrimaryText.variantForLightMode) }
    private var textColor: Color { isOwn ? ownText : .textDarkest }

    private var background: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(isOwn ? ownGround : Color.backgroundLight)
    }

    private func text(of message: MessageViewModel) -> some View {
        var text = message.body.toAttributedStringWithLinks()
        for run in text.runs where run.link != nil {
            // On the ground of an own message a link has the colour of the text, so only the line shows it.
            text[run.range].underlineStyle = Text.LineStyle.single
        }
        return Text(text)
            .font(.regular16)
            .foregroundStyle(textColor)
            .tint(isOwn ? textColor : Color(Brand.shared.linkColor))
            .multilineTextAlignment(.leading)
            .accessibilityIdentifier("Talk.text")
    }

    /// A message can forward others, and those can do it too.
    private func forwarded(_ message: MessageViewModel) -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 4) {
                Text(message.author.isEmpty ? message.date : String(localized: "Forwarded from \(message.author)", bundle: .core))
                    .font(.semibold13)
                    .foregroundStyle(textColor)
                text(of: message)
                ForEach(message.attachments, id: \.self) { file in
                    fileLink(file.shownName, icon: file.isAudio ? .playSolid : Image(uiImage: file.icon), url: file.url, color: textColor)
                }
                if let media = message.mediaComment {
                    fileLink(media.displayName ?? String(localized: "Play", bundle: .core), icon: .playSolid, url: media.url, color: textColor)
                }
                ForEach(message.forwarded) { forwarded($0) }
            }
            .padding(.leading, 10)
            .overlay(alignment: .leading) {
                textColor
                    .opacity(0.4)
                    .frame(width: 2)
            }
        )
    }

    private func fileButton(_ name: String, icon: Image, url: URL?) -> some View {
        fileLink(name, icon: icon, url: url, color: Color(Brand.shared.linkColor))
            .padding(.horizontal, 14)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.backgroundLight)
            )
    }

    private func fileLink(_ name: String, icon: Image, url: URL?, color: Color) -> some View {
        Button {
            message.handleFileNavigation(url: url, controller: controller)
        } label: {
            HStack(spacing: 10) {
                icon
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                Text(name)
                    .font(.regular16)
                    .foregroundStyle(isOwn && color == textColor ? textColor : Color.textDarkest)
                    .multilineTextAlignment(.leading)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("Talk.file")
    }
}
