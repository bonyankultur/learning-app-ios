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

/// One conversation as a talk: the newest message at the bottom.
struct TalkView: View {
    @ObservedObject private var model: TalkViewModel
    @ObservedObject private var details: MessageDetailsViewModel
    @ObservedObject private var receivers: TalkReceivers
    @ObservedObject private var field: TalkFieldViewModel
    @Environment(\.viewController) private var controller
    @Environment(\.appEnvironment) private var env
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var width: CGFloat = 0
    /// Only for the opening. All later scrolls go through `scrollView`.
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var end = TalkEnd()
    private var scrollView: UIScrollView? { controller.value.viewIfLoaded?.outermostScrollView }

    init(model: TalkViewModel) {
        self.model = model
        self.details = model.details
        self.receivers = model.receivers
        self.field = model.field
    }

    var body: some View {
        ScrollView {
            switch details.state {
            case .loading:
                ProgressView()
                    .progressViewStyle(.indeterminateCircle())
                    .tellsWhenSlow()
                    .frame(maxWidth: .infinity)
                    .padding(12)
            case .data:
                talk
            case .empty, .error:
                AUI.StateMessage.failedPage(details.loadFailure, reload: details.retryAfterError)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            }
        }
        .defaultScrollAnchor(details.state == .data ? .bottom : .top)
        .scrollPosition($position)
        .scrollDismissesKeyboard(.interactively)
        .refreshable(action: details.refreshDidTrigger.send)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: details.answersOnTheirWay.count) { old, new in
            guard new > old else { return }
            end.didSend()
            // The new row has no place before the next turn of the main queue.
            DispatchQueue.main.async { scrollView?.moveToEnd() }
        }
        .onChange(of: end.arrivals) { model.didArriveAtNewest() }
        .onAppear { DispatchQueue.main.async { model.didAppear() } }
        .onScrollPhaseChange { old, new, context in
            if new == .tracking || new == .interacting { end.willScroll() }
            if new == .idle { end.didStop() }
            guard new == .idle, old == .interacting || old == .decelerating else { return }
            let geometry = context.geometry
            let part = (geometry.contentOffset.y + geometry.contentInsets.top) / max(geometry.contentSize.height, 1)
            end.didScroll(isAtEnd: TalkEnd.Place(geometry).isAtEnd, part: part)
        }
        .onScrollGeometryChange(for: TalkEnd.Place.self) {
            TalkEnd.Place($0)
        } action: { old, new in
            let move = end.move(from: old, to: new)
            guard details.state == .data, scrollView?.make(move, contentHeight: new.room.contentHeight) == false else { return }
            DispatchQueue.main.async {
                guard end.latest == move, let scrollView, !scrollView.isHeld else { return }
                _ = scrollView.make(move, contentHeight: new.room.contentHeight)
            }
        }
        .task(id: end.roomChanges) {
            // In the log of an iPad, the steps of one turn were up to half a second apart.
            try? await Task.sleep(for: .seconds(0.7))
            guard !Task.isCancelled, let scrollView else { return }
            let move = end.didSettle(at: scrollView.placeInTalk)
            if details.state == .data, !scrollView.isHeld { _ = scrollView.make(move, contentHeight: scrollView.contentSize.height) }
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, _ in scrollView?.takeBackFromTheSide() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if details.state == .data, details.isReplyButtonVisible, let compose = field.compose {
                TalkFieldView(
                    field: field,
                    compose: compose,
                    receivers: receivers,
                    canReplyAll: !details.isStudentAccessRestricted,
                    accountText: model.accountText
                )
            }
        }
        .notUpdatedLine(isShown: details.isNotUpdated)
        .toolbar {
            // Not before the names are there: iOS can keep the size of an empty title, and then nobody sees the name that comes later.
            if model.hasTitle {
                ToolbarItem(placement: .principal) {
                    AUI.NavigationBarTitleView(
                        title: model.title,
                        subtitle: model.subtitle,
                        shorterTitles: model.shorterTitles,
                        shorterSubtitles: model.shorterSubtitles
                    )
                }
            }
            if model.openedFrom != nil {
                ToolbarItem(placement: .topBarLeading) {
                    BackToContactsButton { UnsentPages.closeSheet(of: controller.value, env: env) }
                }
            }
            if !details.isReadOnly {
                ToolbarItem(placement: .topBarTrailing) { menu }
            }
        }
        .navigationTitle(Text(verbatim: model.hasTitle ? model.title : ""))
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.backgroundLightest)
        .snackBar(viewModel: details.snackBarViewModel)
        .confirmationAlert(
            isPresented: $details.isShowingCancelDialog,
            presenting: details.confirmAlert
        )
        .onAppear {
            showTabs(false)
            model.isOnScreen = true
        }
        .onDisappear {
            showTabs(true)
            model.isOnScreen = false
        }
    }

    var isSaveFailing: Bool { field.compose?.isSaveFailing == true }

    /// The field stands where the tabs are on a phone. On an iPad they are at the top.
    private func showTabs(_ isShown: Bool) {
        // The page below the contacts has hidden them, and it still needs their place.
        if UIDevice.current.userInterfaceIdiom == .phone, model.openedFrom == nil { env.tabBar(isVisible: isShown) }
    }

    private var talk: some View {
        VStack(spacing: 0) {
            Text(details.subject)
                .font(.regular14)
                .foregroundStyle(Color.textDark)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("Talk.subject")
            ForEach(model.days) { day in
                if !day.title.isEmpty {
                    Text(day.title)
                        .font(.regular14)
                        .foregroundStyle(Color.textDark)
                        .padding(.horizontal, 16)
                        .padding(.top, 20)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(day.bubbles) { bubble in
                    if let message = model.messages[bubble.id] { row(bubble, message) }
                }
            }
            // They come with the newest first, as the drafts in the list of messages.
            ForEach(details.answersOnTheirWay.reversed()) { row($0) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    // MARK: - Messages

    private func row(_ bubble: TalkTimeline.Bubble, _ message: MessageViewModel) -> some View {
        place(isOwn: bubble.isOwn) {
            if let id = bubble.writerID {
                Text(model.name(ofID: id))
                    .font(.regular14)
                    .foregroundStyle(Color.textDark)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    // Each message says who has written it.
                    .accessibilityHidden(true)
            }
            TalkBubbleView(message: message, isOwn: bubble.isOwn)
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contextMenu { actions(for: message) }
                .accessibilityElement(children: .contain)
                .accessibilityLabel([message.author, message.date].joined(separator: ", "))
                .accessibilityActions { actions(for: message) }
            if let text = model.onlyToText(bubble) { small(Text(text)) }
            if let time = bubble.time {
                small(Text(time))
                    .accessibilityHidden(true)
            }
            if let files = details.leftOutFiles[message.id] {
                UnsentCommentsView(
                    comments: [files],
                    buttonColor: .accentColor,
                    send: { details.sendLeftOutFiles($0, from: controller) },
                    remove: { details.askToRemoveLeftOutFiles($0, from: controller) }
                )
            }
        }
    }

    /// The server does not have these yet, so there is nothing to forward or delete.
    private func row(_ answer: AnswerOnItsWay) -> some View {
        place(isOwn: true) {
            TalkBubbleView(message: details.message(for: answer), isOwn: true, isPale: answer.state != .notSent)
                .contextMenu { copyButton(answer.text) }
            if let text = model.receiverText(of: answer) { small(Text(text)) }
            if let link = answer.linkText {
                Button {
                    details.open(answer, from: controller)
                } label: {
                    HStack(spacing: 8) {
                        Text(model.stateText(of: answer))
                            .font(.regular14)
                        Text(link)
                            .font(.semibold14)
                    }
                    .foregroundStyle(answer.state == .notSent ? Color.textDanger : .textDark)
                    .padding(.horizontal, 6)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("Talk.openAnswer")
            } else {
                small(Text(model.stateText(of: answer)))
            }
        }
    }

    private func place(isOwn: Bool, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: isOwn ? .trailing : .leading, spacing: 4, content: content)
            // A line as long as the whole page is hard to read on an iPad.
            .frame(maxWidth: min(520, max(width, 1) * 0.78), alignment: isOwn ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: isOwn ? .trailing : .leading)
            .padding(.horizontal, 16)
            .padding(.top, 6)
    }

    private func small(_ text: Text) -> some View {
        text
            .font(.regular12)
            .foregroundStyle(Color.textDark)
            .padding(.horizontal, 6)
    }

    @ViewBuilder
    private func actions(for message: MessageViewModel) -> some View {
        copyButton(message.body)
        if !details.isReadOnly {
            item(Text("Forward", bundle: .core), icon: .forwardLine) {
                details.forwardTapped(message: message.conversationMessage, viewController: controller)
            }
            if !details.isStudentAccessRestricted {
                item(Text("Delete", bundle: .core), icon: .trashLine, role: .destructive) {
                    details.deleteMessageTapped(message: message.conversationMessage, viewController: controller)
                }
            }
        }
    }

    private func copyButton(_ text: String) -> some View {
        item(Text("Copy", bundle: .core), icon: Image(systemName: "doc.on.doc")) {
            UIPasteboard.general.string = text
        }
    }

    private func item(_ title: Text, icon: Image, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            Label { title } icon: { icon }
        }
    }

    // MARK: - Menu

    private var menu: some View {
        let conversation = details.conversations.first
        return Menu {
            if conversation?.workflowState == .read {
                item(Text("Mark as Unread", bundle: .core), icon: .nextUnreadLine) { details.updateState.send(.unread) }
            } else {
                item(Text("Mark as Read", bundle: .core), icon: .markReadLine) { details.updateState.send(.read) }
            }
            item(Text("Forward", bundle: .core), icon: .forwardLine) { details.forwardTapped(viewController: controller) }
            if details.allowArchive {
                if conversation?.workflowState == .archived {
                    item(Text("Unarchive", bundle: .core), icon: .unarchiveLine) { details.updateState.send(.read) }
                } else {
                    item(Text("Archive", bundle: .core), icon: .archiveLine) { details.updateState.send(.archived) }
                }
            }
            if let conversation, !details.isStudentAccessRestricted {
                item(Text("Delete Conversation", bundle: .core), icon: .trashLine, role: .destructive) {
                    details.deleteConversationDidTap.send((conversation.id, controller))
                }
            }
        } label: {
            Image.moreSolid
        }
        .accessibilityLabel(Text("More options", bundle: .core))
        .accessibilityIdentifier("Talk.more")
    }
}

private extension TalkEnd.Place {

    init(_ geometry: ScrollGeometry) {
        self.init(
            offset: geometry.contentOffset.y,
            container: geometry.containerSize,
            topInset: geometry.contentInsets.top,
            contentHeight: geometry.contentSize.height
        )
    }
}

extension TalkView: KeepsUnsentWorkView {
    var keepsUnsentWork: Bool { field.compose?.isSavedAsDraft != false }

    func willCloseForAnotherUser() {
        field.close()
    }
}
