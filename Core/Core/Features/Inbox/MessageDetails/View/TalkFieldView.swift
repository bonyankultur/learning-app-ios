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

/// Who gets the message, and below it the field to write it.
struct TalkFieldView: View {
    @ObservedObject var field: TalkFieldViewModel
    @ObservedObject var compose: ComposeMessageViewModel
    @ObservedObject var receivers: TalkReceivers
    /// "Reply All" is not for everybody.
    let canReplyAll: Bool
    /// False where the title of the page says it, because there is only one who can get it.
    var showsReceivers = true
    /// See `GuardianTalk`.
    var contactText: String?

    @Environment(\.viewController) private var controller
    @Environment(\.appEnvironment) private var env
    /// It also draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isWaitingLong = false
    @ScaledMetric private var uiScale: CGFloat = 1
    /// The three signs beside the field grow together, and not so much that the field gets too narrow.
    private var signScale: CGFloat { min(uiScale.iconScale, 1.5) }

    var body: some View {
        // The button below gives back this same line. So a press sends only to those who stood here when it was drawn.
        let line = field.pressedLine ?? TalkLine(of: receivers)
        VStack(alignment: .leading, spacing: 8) {
            if let contactText {
                Text(contactText)
                    .font(.regular14)
                    .foregroundStyle(Color.textDarkest)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 8)
            }
            if !showsReceivers {
                SwiftUI.EmptyView()
            } else if dynamicTypeSize.isAccessibilitySize {
                // With the keyboard there is no room for a long line. It must not be cut: its end says what the person can do.
                UpToHeightOfContent {
                    ScrollView {
                        lineView(line)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            } else {
                lineView(line)
            }
            if !compose.attachments.isEmpty { files }
            if let text = compose.heldText { note(text, isRed: false) }
            HStack(alignment: .bottom, spacing: 4) {
                addButton(line)
                textField
                if field.hasContent { sendButton(line) } else { recordButton(line) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        // Also behind the keyboard: the small bar of an iPad with its own keyboard is glass, and messages were to be seen below the field.
        .background { Color.backgroundLightest.ignoresSafeArea(.all, edges: .bottom) }
        .onChange(of: line, initial: true) { _, line in receivers.didShow(line) }
        // Here and not on the page around it: only this view is drawn again when the message changes.
        .onChange(of: compose.isSaveFailing) { UnsentPages.watchTheWayBack(of: controller.value, env: env) }
        .task(id: line.waiting) {
            // Mostly the answer comes at once, and a text that comes and goes is only noise.
            isWaitingLong = false
            guard line.waiting != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { isWaitingLong = true }
        }
        .modifier(ComposeMessagePickers(model: compose))
        .modifier(ComposeMessageAlerts(model: compose))
        .sheet(item: $field.openedNames) { names in
            TalkPeopleView(receivers: receivers, purpose: names, canReplyAll: canReplyAll, close: { field.openedNames = nil }, send: { line in
                field.send(line, from: controller)
            })
            .losesNothingWhenClosed()
        }
    }

    // MARK: - Line

    private func lineView(_ line: TalkLine) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                field.openNames()
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    switch line.kind {
                    case .names:
                        Text("To", bundle: .core)
                            .font(line.isStrong ? .bold14 : .regular14)
                            .foregroundStyle(line.isStrong ? Color.textDarkest : .textDark)
                    case .several, .nobody:
                        Image(systemName: "exclamationmark.triangle")
                            .font(.semibold14)
                            .foregroundStyle(Color.textDanger)
                    }
                    Text(line.text)
                        .font(line.isStrong ? .bold14 : .semibold14)
                        .foregroundStyle(line.kind == .names ? Color.textDarkest : .textDanger)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "chevron.down")
                        .font(.semibold12)
                        .foregroundStyle(Color.textDark)
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 32)
                // Its place is always there, so the field does not move when it comes or goes.
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(line.isStrong ? Color.backgroundLight : .clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(line.spokenText)
            .accessibilityHint(Text("Shows who gets the message", bundle: .core))
            .accessibilityIdentifier("Talk.receivers")

            // The line above says them too.
            SwiftUI.Group {
                ForEach(line.notes, id: \.self) { note($0.text, isRed: $0.isRed) }
                if isWaitingLong, let waiting = line.waiting { note(waiting.text, isRed: false) }
            }
            .padding(.horizontal, 8)
            .accessibilityHidden(true)
            if line.canRetry {
                Button {
                    receivers.askAgain()
                } label: {
                    Text("Retry", bundle: .core)
                        .font(.semibold14)
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private func note(_ text: String, isRed: Bool) -> some View {
        Text(text)
            .font(.regular14)
            .foregroundStyle(isRed ? Color.textDanger : .textDark)
            .multilineTextAlignment(.leading)
    }

    // MARK: - Field

    /// The text view keeps its first binding for ever, and each message has a model of its own. So the binding looks for the one of now.
    private var text: Binding<String> {
        Binding(
            get: { [field] in field.compose?.bodyText ?? "" },
            set: { [field] in field.compose?.bodyText = $0 }
        )
    }

    private var textField: some View {
        AUI.ScrollableTextEditor(
            text: text,
            placeholder: String(localized: "Message", bundle: .core),
            font: .regular16,
            lineLimit: 5,
            minLines: 1
        )
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.borderMedium, lineWidth: 1)
        )
        .disabled(compose.isReadOnly)
        .accessibilityLabel(Text("Message", bundle: .core))
        .accessibilityIdentifier("Talk.field")
    }

    private func addButton(_ line: TalkLine) -> some View {
        iconButton(.addLine, label: Text("Add attachment", bundle: .core), line: line) {
            compose.attachmentButtonDidTap(viewController: controller)
        }
        .accessibilityIdentifier("Talk.add")
    }

    private func recordButton(_ line: TalkLine) -> some View {
        iconButton(Image(systemName: "mic"), label: Text("Record audio", bundle: .core), line: line) {
            field.record(from: controller)
        }
        .accessibilityIdentifier("Talk.record")
    }

    /// In dark the colour of the button is too dark for a thin sign.
    private func iconButton(_ icon: Image, label: Text, line: TalkLine, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon
                .resizable()
                .scaledToFit()
                .foregroundStyle(field.canAddFiles ? Color(Brand.shared.linkColor) : .textDark)
                .opacity(field.canAddFiles ? 1 : 0.4)
                .frame(width: 24 * signScale, height: 24 * signScale)
                .frame(width: 44 * signScale, height: 44 * signScale)
                .contentShape(Rectangle())
        }
        .disabled(compose.isReadOnly || !field.canAddFiles)
        .accessibilityLabel(label)
        .accessibilityValue(field.canAddFiles ? "" : line.reasonItIsOff ?? "")
    }

    private func sendButton(_ line: TalkLine) -> some View {
        let isActive = compose.sendButtonActive && receivers.canSend && !compose.isSending
        return Button {
            field.send(line, from: controller)
        } label: {
            SwiftUI.Group {
                if compose.isSending {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.up")
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.semibold)
                        .foregroundStyle(Color(Brand.shared.buttonPrimaryText))
                        .frame(width: 16 * signScale, height: 16 * signScale)
                        .frame(width: 36 * signScale, height: 36 * signScale)
                        .background(Circle().fill(Color(Brand.shared.buttonPrimaryBackground)))
                        .opacity(isActive ? 1 : 0.4)
                }
            }
            .frame(width: 44 * signScale, height: 44 * signScale)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isActive)
        .accessibilityLabel(compose.isSending ? Text("Sending…", bundle: .core) : Text("Send", bundle: .core))
        .accessibilityValue(receivers.canSend ? "" : line.reasonItIsOff ?? "")
        .accessibilityIdentifier("Talk.send")
    }

    // MARK: - Files

    private var files: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(compose.attachments, id: \.self) { file in
                    TalkFileRow(
                        file: file,
                        isGone: compose.isGone(file),
                        open: { compose.didSelectFile.accept((controller, file.url)) },
                        retry: { compose.didTapRetryFile.accept(file) },
                        remove: { compose.didRemoveFile.accept(file) }
                    )
                }
            }
        }
        // The keyboard and the messages need the rest.
        .frame(maxHeight: 150)
        .fixedSize(horizontal: false, vertical: true)
        .disabled(compose.isSending)
    }
}

/// Makes a `ScrollView` as high as its content, and less high if there is no room. Alone it takes all the room there is.
private struct UpToHeightOfContent: Layout {
    /// One line can always be touched.
    private static let minHeight: CGFloat = 44

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) else { return .zero }
        let height = max(proposal.height ?? content.height, Self.minHeight)
        return CGSize(width: content.width, height: min(height, content.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// A file that goes out with the message.
private struct TalkFileRow: View {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ObservedObject var file: File
    let isGone: Bool
    let open: () -> Void
    let retry: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.shownName)
                        .font(.regular14)
                        .foregroundStyle(Color.textDarkest)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    if let problem {
                        problem
                            .font(.regular14)
                            .foregroundStyle(Color.textDanger)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if file.isUploading {
                ProgressView()
                    .accessibilityLabel(Text("Uploading", bundle: .core))
            }
            if file.uploadError != nil, !isGone {
                Button(action: retry) {
                    Text("Retry", bundle: .core)
                        .font(.semibold14)
                        .foregroundStyle(Color.accentColor)
                        .frame(minHeight: 44)
                }
            }
            Button(action: remove) {
                Image.xLine
                    .foregroundStyle(Color.textDark)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("Remove attachment", bundle: .core))
        }
        .padding(.leading, 14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.backgroundLight)
        )
    }

    /// The other errors come from the server, and they are not written for the person.
    private var problem: Text? {
        if isGone { return Text("The file is no longer here. Add it again.", bundle: .core) }
        guard let error = file.uploadError else { return nil }
        let notPossibleNow = UnsentComment.notPossibleNow.localizedDescription
        return error == notPossibleNow ? Text(notPossibleNow) : Text("Failed to upload", bundle: .core)
    }
}
