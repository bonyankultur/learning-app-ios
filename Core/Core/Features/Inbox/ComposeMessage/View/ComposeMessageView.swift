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

public struct ComposeMessageView: View, ScreenViewTrackable {
    @ObservedObject private(set) var model: ComposeMessageViewModel
    @ObservedObject private var families: FamilyReceiversViewModel
    @Environment(\.viewController) private var controller
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric private var uiScale: CGFloat = 1
    public let screenViewTrackingParameters: ScreenViewTrackingParameters
    @State private var recipientViewHeight: CGFloat = .zero
    @State private var searchTextFieldHeight: CGFloat = .zero

    private enum FocusedInput {
        case subject
        case message
        case search
    }
    @FocusState private var focusedInput: FocusedInput?

    private let defaultVerticalPaddingValue: CGFloat = 12
    private let defaultHorizontalPaddingValue: CGFloat = 16

    init(model: ComposeMessageViewModel) {
        self.model = model
        self.families = model.families

        screenViewTrackingParameters = ScreenViewTrackingParameters(
            eventName: "/conversations/compose"
        )
    }

    public var body: some View {
        ScrollViewReader { page in
            screen
                .onChange(of: families.stopCount) {
                    // The line can be far above the text that the teacher has just written.
                    withAnimation { page.scrollTo(Self.familyStatusID, anchor: .top) }
                }
        }
    }

    private static let familyStatusID = "familyStatus"

    private var screen: some View {
        // Also while the message is sent: the person can read it then.
        BaseScreen(state: .data, config: .notRefreshable) { geometry in
            baseScreenView(geometry)
                .font(.regular12)
                .foregroundColor(.textDarkest)
                .background(
                    Color
                        .backgroundLightest
                        .onTapGesture {
                            model.clearSearchedRecipients()
                            focusedInput = nil
                        }
                )
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        cancelButton
                    }

                    if let title = model.barTitle {
                        ToolbarItem(placement: .principal) {
                            AUI.NavigationBarTitleView(title: title, subtitle: model.barSubtitle)
                        }
                    }

                    if model.isSendButtonVisible {
                        ToolbarItem(placement: .topBarTrailing) {
                            sendButton
                        }
                    }
                }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let text = model.heldText { heldLine(text) }
        }
        .background(Color.backgroundLightest)
        .navigationTitle(Text(verbatim: model.barTitle ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: model.isSending) { _, isSending in
            if isSending { focusedInput = nil }
        }
        .onChange(of: model.heldText) { _, text in
            if let text { UIAccessibility.announce(text) }
        }
        .onChange(of: model.barSubtitle) { _, text in
            if let text { UIAccessibility.announce(text) }
        }
        .onAppear { model.pageDidAppear(controller) }
        .fileImporter(
            isPresented: $model.isFilePickerVisible,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                model.addFiles(urls: urls)
            case .failure:
                break
            }
        }
        .sheet(isPresented: $model.isImagePickerVisible) { photoLibrary }
        .fullScreenCover(isPresented: $model.isTakePhotoVisible) { camera }
        .sheet(isPresented: $model.isAudioRecordVisible) {
            AttachmentPickerAssembly.makeAudioRecorder(env: model.env, onSelect: model.addFile)
                .interactiveDismissDisabled()
                // A recording has a warning of its own, see `UnsentRecording`.
                .losesNothingWhenClosed()
        }
        .alert(
            Text("Save this message as a draft?", bundle: .core),
            isPresented: $model.isShowingCancelDialog
        ) {
            Button {
                model.saveDraftButtonDidTap(controller)
            } label: {
                Text("Save Draft", bundle: .core)
            }
            Button(role: .destructive) {
                model.deleteDraftButtonDidTap(controller)
            } label: {
                Text("Delete", bundle: .core)
            }
            Button(role: .cancel) {} label: {
                Text("Continue Writing", bundle: .core)
            }
        }
        .alert(
            Text("The file could not be saved", bundle: .core),
            isPresented: $model.isShowingFileNotSavedAlert
        ) {
            Button(role: .cancel) {} label: {
                Text("Continue Writing", bundle: .core)
            }
            Button {
                model.closeWithoutFileButtonDidTap(controller)
            } label: {
                Text("Close Without the File", bundle: .core)
            }
        } message: {
            Text("The text is saved as a draft, but the file is not included. The storage may be full.", bundle: .core)
        }
        .alert(
            Text("The message cannot be saved, because the storage is full.", bundle: .core),
            isPresented: $model.isShowingNotSavedAlert
        ) {
            Button(role: .cancel) {} label: {
                Text("Continue Writing", bundle: .core)
            }
            Button(role: .destructive) {
                model.closeWithoutSavingButtonDidTap(controller)
            } label: {
                Text("Close Without Saving", bundle: .core)
            }
        }
        .errorAlert(
            isPresented: $model.isShowingFileNotAddedAlert,
            presenting: model.fileNotAddedAlert
        )
        .errorAlert(
            isPresented: $model.isShowingSaveErrorAlert,
            presenting: model.saveErrorAlert
        )
        .confirmationAlert(
            isPresented: $model.isShowingErrorDialog,
            presenting: model.errorAlert
        )
        .confirmationAlert(
            isPresented: $model.isShowingSendAgainDialog,
            presenting: model.sendAgainAlert
        )
        .alert(
            Text("The server did not answer", bundle: .core),
            isPresented: $model.isShowingNoAnswerAlert
        ) {
            Button {
                model.waitButtonDidTap(controller)
            } label: {
                Text("Wait", bundle: .core)
            }
            .keyboardShortcut(.defaultAction)
            Button {
                model.sendAnywayButtonDidTap()
            } label: {
                Text("Send Anyway", bundle: .core)
            }
        } message: {
            Text("The message can still arrive. If you send it again, it can come two times.", bundle: .core)
        }
        .alert(
            Text("The message was not sent to everybody", bundle: .core),
            isPresented: $model.isShowingNotAllAlert
        ) {
            Button {
                model.didTapSend.accept(controller)
            } label: {
                Text("Retry", bundle: .core)
            }
            .keyboardShortcut(.defaultAction)
            Button {
                model.saveDraftButtonDidTap(controller)
            } label: {
                Text("Save Draft", bundle: .core)
            }
        } message: {
            Text(model.notAllText)
        }
        .errorAlert(
            isPresented: $model.isShowingNotReachedAlert,
            presenting: model.notReachedAlert,
            buttonAction: model.didReadNotReachedAlert
        )
    }

    @ViewBuilder
    private func baseScreenView(_ geometry: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            if model.isMaybeSent, !model.isSending { maybeSentView }
            if let text = model.partlySentText {
                VStack(alignment: .leading, spacing: 4) {
                    Text(text)
                        .font(.semibold14)
                    if model.hasSomebodyGotIt {
                        Text("Some people have the message already, so the text cannot be changed.", bundle: .core)
                            .font(.regular14)
                    }
                }
                .foregroundStyle(Color.textDark)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, defaultHorizontalPaddingValue)
                .padding(.top, defaultVerticalPaddingValue)
                .accessibilityIdentifier("ComposeMessage.partlySent")
            }
            if model.isWaitingForAnswer {
                Text("Waiting for an answer", bundle: .core)
                    .font(.semibold14)
                    .foregroundStyle(Color.textDark)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, defaultHorizontalPaddingValue)
                    .padding(.top, defaultVerticalPaddingValue)
                    .accessibilityIdentifier("ComposeMessage.waiting")
            }
            headerView
                .onAppear {
                    model.showSearchRecipientsView = false
                    focusedInput = nil
                }
            separator
            if model.isCourseVisible {
                courseView
                    .disabled(model.isReadOnly)
                separator
            }
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    propertiesView
                    separator

                    bodyView(geometry: geometry)
                        .disabled(model.isReadOnly)
                    attachmentsView
                        .disabled(model.isSending)
                    if !model.includedMessages.isEmpty {
                        includedMessages
                    }
                    // This Rectangle adds extra height to ensure smoother display of the list of recipients
                    // without affecting the UI or any logic.
                    Rectangle()
                        .fill(Color.clear)
                        .frame(height: 150)
                        .allowsHitTesting(false)
                }
                if model.showSearchRecipientsView {
                    RecipientFilterView(recipients: model.searchedRecipients) { selectedRecipient in
                        model.showSearchRecipientsView = false
                        model.textRecipientSearch = ""
                        model.didSelectRecipient.accept(selectedRecipient)
                    }
                    .accessibilityHidden(true)
                    .offset(y: model.recipients.isEmpty ? searchTextFieldHeight : recipientViewHeight + searchTextFieldHeight)
                    .padding(.horizontal, 35)
                    .fixedSize(horizontal: false, vertical: true)
                    .animation(.smooth, value: model.showSearchRecipientsView)
                }

            }
        }
    }

    /// The only button to send. It stays in the bar, because the keyboard and a long page push everything else off the screen.
    private var sendButton: some View {
        SwiftUI.Group {
            if model.looksSending {
                ProgressView()
                    .accessibilityLabel(Text("Sending…", bundle: .core))
                    .accessibilityIdentifier("ComposeMessage.sending")
            } else if model.isWaitingForAnswer || model.isPartlySent {
                Button {
                    model.didTapSend.accept(controller)
                } label: {
                    (model.isPartlySent ? Text("Continue Sending", bundle: .core) : Text("Send Anyway", bundle: .core))
                        .font(.semibold16)
                        .toolbarItemForegroundStyle(Color.accentColor)
                }
                .accessibilityIdentifier("ComposeMessage.sendAnyway")
            } else if #available(iOS 26, *) {
                Button {
                    model.didTapSend.accept(controller)
                } label: {
                    sendArrow
                }
                .buttonStyle(.glassProminent)
                .accessibilityLabel(Text("Send", bundle: .core))
                .accessibilityIdentifier("ComposeMessage.send")
            } else {
                Button {
                    model.didTapSend.accept(controller)
                } label: {
                    legacySendButtonImage
                }
                .accessibilityLabel(Text("Send", bundle: .core))
                .accessibilityIdentifier("ComposeMessage.send")
            }
        }
        .disabled(!model.sendButtonActive && !model.looksSending)
        // The ring is smaller than the arrow, so at the top it would not stand in the middle of its circle.
        .frame(maxHeight: .infinity, alignment: model.looksSending ? .center : .top)
    }

    /// iOS draws the arrow black in dark mode. On the dark grey ground of a button that is not active, nobody can read that.
    @ViewBuilder
    private var sendArrow: some View {
        if colorScheme == .dark, !model.sendButtonActive {
            Image.arrowUpSolid
                .resizable()
                .foregroundStyle(Color.backgroundMedium.variantForLightMode)
        } else {
            Image.arrowUpSolid
                .resizable()
        }
    }

    private var separator: some View {
        Color.borderMedium
            .frame(height: 0.5)
    }

    private var cancelButton: some View {
        Button {
            model.didTapCancel.accept(controller)
        } label: {
            (model.isSending && model.isSendSlow ? Text("Close", bundle: .core) : Text("Cancel", bundle: .core))
                .font(.regular16)
                .toolbarItemForegroundStyle(Color.accentColor)
                .accessibilityIdentifier("ComposeMessage.cancel")
        }
        // The message is on its way, and nothing can take it back.
        .disabled(model.isSending && !model.isSendSlow || model.isClosingAfterFamilies)
    }

    private var maybeSentView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("The message may already have been sent.", bundle: .core)
                .font(.semibold16)
                .foregroundStyle(Color.textDarkest)
            Text("Look under Sent to see if the message is there.", bundle: .core)
                .font(.regular14)
                .foregroundStyle(Color.textDark)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) { maybeSentButtons }
                VStack(alignment: .leading, spacing: 0) { maybeSentButtons }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, defaultHorizontalPaddingValue)
        .padding(.top, defaultVerticalPaddingValue)
        .alert(
            Text("Delete this message?", bundle: .core),
            isPresented: $model.isShowingDeleteDialog
        ) {
            Button(role: .cancel) {} label: {
                Text("Cancel", bundle: .core)
            }
            Button(role: .destructive) {
                model.deleteDraftButtonDidTap(controller)
            } label: {
                Text("Delete", bundle: .core)
            }
        } message: {
            Text("You cannot get it back.", bundle: .core)
        }
    }

    @ViewBuilder
    private var maybeSentButtons: some View {
        Button {
            model.sendAgainButtonDidTap(controller)
        } label: {
            Text("Send Again", bundle: .core)
                .font(.semibold16)
                .foregroundStyle(Color.accentColor)
                .frame(minHeight: 44)
        }
        .disabled(!model.sendButtonActive)
        .accessibilityIdentifier("ComposeMessage.sendAgain")
        Button {
            model.isShowingDeleteDialog = true
        } label: {
            Text("Delete", bundle: .core)
                .font(.semibold16)
                .foregroundStyle(Color.textDanger)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("ComposeMessage.delete")
    }

    private func heldLine(_ text: String) -> some View {
        Text(text)
            .font(.regular14)
            .foregroundStyle(Color.textDark)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, defaultHorizontalPaddingValue)
            .padding(.vertical, 8)
            .background(Color.backgroundLightest)
            .accessibilityIdentifier("ComposeMessage.held")
    }

    @available(iOS, deprecated: 26, message: "Non-legacy version exists")
    private var legacySendButtonImage: some View {
        Image.circleArrowUpSolid
            .resizable()
            .frame(width: 40 * uiScale.iconScale, height: 40 * uiScale.iconScale)
            .foregroundStyle(model.sendButtonActive ? .accentColor : Color.backgroundMedium)
    }

    var photoLibrary: some View {
        AttachmentPickerAssembly.makeImagePicker(onSelect: model.addFile)
            .losesNothingWhenClosed()
    }

    /// Without the mark of the other sheets: a picture that the person has not used yet is lost.
    var camera: some View {
        AttachmentPickerAssembly.makeImageRecorder(onSelect: model.addFile)
            .ignoresSafeArea()
    }

    private var addRecipientButton: some View {
        Button {
            model.addRecipientButtonDidTap(viewController: controller)
        } label: {
            Image.addLine
                .foregroundColor(Color.textDarkest)
                .padding(.vertical, 12)
        }
        .accessibilityLabel(Text("Add recipient", bundle: .core))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("ComposeMessage.addRecipient")
    }

    private var headerView: some View {
        Text(model.subject.isEmpty ? model.title : model.subject)
            .accessibilityIdentifier("ComposeMessage.subjectLabel")
            .accessibilityAddTraits(.isHeader)
            .multilineTextAlignment(.leading)
            .font(.semibold22)
            .foregroundColor(.textDarkest)
            .onTapGesture {
                focusedInput = .subject
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, defaultHorizontalPaddingValue)
            .padding(.vertical, defaultVerticalPaddingValue)
            .frame(minHeight: 52)
    }

    private var propertiesView: some View {
        VStack(spacing: 0) {
            if model.selectedContext != nil || model.alwaysShowRecipients {
                toView
                if let text = model.reachText {
                    Text(text)
                        .font(.regular14)
                        .foregroundStyle(Color.textDark)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, defaultHorizontalPaddingValue)
                        .padding(.bottom, defaultVerticalPaddingValue)
                        // VoiceOver reads it with "To".
                        .accessibilityHidden(true)
                }
                if let text = model.anonymousTaskText {
                    Text(text)
                        .font(.regular14)
                        .foregroundStyle(Color.textDark)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, defaultHorizontalPaddingValue)
                        .padding(.bottom, defaultVerticalPaddingValue)
                }
                if let text = model.nobodyText {
                    Text(text)
                        .font(.regular14)
                        .foregroundStyle(Color.textDanger)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, defaultHorizontalPaddingValue)
                        .padding(.bottom, defaultVerticalPaddingValue)
                }
                // Its button must work on a page that is only for reading too.
                if families.hasStatus, !model.isForFirstPress {
                    FamilyStatusView(model: families, canAdd: canAddGuardians, showUnreached: model.unreachedDidTap)
                        .id(Self.familyStatusID)
                        .padding(.horizontal, defaultHorizontalPaddingValue)
                        .padding(.bottom, defaultVerticalPaddingValue)
                }
                // The one receiver is fixed here, so nothing else says that the guardians can get the message too.
                if model.isRecipientsDisabled, canAddGuardians, let family = families.familyWithoutGuardians(of: model.recipients) {
                    AddGuardiansButton { families.openedFamily = family }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, defaultHorizontalPaddingValue)
                }
                separator
            }
            subjectView
                .disabled(model.isReadOnly)
            if !model.families.hasTargets && !model.isIndividualDisabled && !model.isBulkMessagingEnforcedBasedOnStudentAccessRestriction {
                separator
                individualView
                    .disabled(model.isReadOnly)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .sheet(item: $model.openedList) { ReceiverListView(model: model, opened: $0).losesNothingWhenClosed() }
        .sheet(item: $families.openedFamily) { FamilyNamesView(model: families, family: $0).losesNothingWhenClosed() }
    }

    private var canAddGuardians: Bool { !model.isReadOnly && !model.hasFixedReceivers }

    private var courseSelectorAccessibilityLabel: Text {
        model.selectedContext == nil ? Text("Select course", bundle: .core) : Text("Selected course: \(model.selectedContext!.name)", bundle: .core)
    }

    private var courseView: some View {
        Button {
            model.courseSelectButtonDidTap(viewController: controller)
        } label: {
            HStack {
                Text("Course", bundle: .core)
                    .font(.regular16, lineHeight: .condensed)
                    .foregroundColor(.textDark)
                    .accessibilityIdentifier("ComposeMessage.course")
                if let context = model.selectedContext {
                    Text(context.name)
                        .font(.regular16, lineHeight: .condensed)
                        .multilineTextAlignment(.leading)
                        .foregroundColor(.textDarkest)
                }
                Spacer()
                if !model.isContextDisabled { AUI.DisclosureIndicator() }
            }
            .padding(.horizontal, defaultHorizontalPaddingValue)
            .padding(.vertical, defaultVerticalPaddingValue)
        }
        .disabled(model.isContextDisabled)
        .opacity(model.isContextDisabled ? 0.6 : 1)
        .accessibilityLabel(courseSelectorAccessibilityLabel)
    }

    /// Nobody can press them while the message goes out. If the receivers are always fixed, the whole row is dim already.
    private var areReceiverButtonsDimmed: Bool { model.isReadOnly && !model.isRecipientsDisabled }

    private var toView: some View {
        HStack(alignment: .top) {
            toRecipientText
            VStack {
                if !model.recipients.isEmpty {
                    recipientsView
                        .accessibilitySortPriority(1)
                }

                if model.isCourseVisible {
                    TextField("", text: $model.textRecipientSearch, prompt: toPromptText)
                        .font(.regular16)
                        .focused($focusedInput, equals: .search)
                        .foregroundColor(.textDark)
                        .frame(minHeight: 50)
                        .frame(maxHeight: .infinity, alignment: .center)
                        .padding(.leading, 5)
                        .accessibilityHidden(false)
                        .accessibilityLabel(Text("Search for recipients", bundle: .core))
                        .accessibilityAddTraits(.isSearchField)
                        .readingFrame { frame in
                            searchTextFieldHeight = frame.height - 5
                        }
                        .disabled(model.isReadOnly || model.isRecipientsDisabled)
                }
            }
            Spacer()

            if model.isCourseVisible {
                addRecipientButton
                    .disabled(model.isReadOnly || model.isRecipientsDisabled)
                    .opacity(areReceiverButtonsDimmed ? RecipientPillView.dimmedOpacity : 1)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .animation(.easeInOut, value: model.recipients.isEmpty)
        .accessibilityElement(children: .contain)
        .padding(.horizontal, defaultHorizontalPaddingValue)
        .opacity(model.isRecipientsDisabled ? 0.6 : 1)
    }

    private var toPromptText: Text {
        Text(String(localized: "Type to search", bundle: .core))
            .foregroundColor(.textPlaceholder)
    }

    private var toRecipientText: some View {
        Text("To", bundle: .core)
            .font(.regular16, lineHeight: .condensed)
            .foregroundColor(.textDark)
            .padding(.vertical, 12)
            .accessibilityLabel([String(localized: "To", bundle: .core), model.reachText].compactMap { $0 }.joined(separator: ", "))
            .accessibilitySortPriority(3)
            .accessibilityIdentifier("ComposeMessage.to")
    }

    private func didTap(on recipient: Recipient) -> (() -> Void)? {
        if let family = model.families.family(of: recipient) { return { model.families.openedFamily = family } }
        return recipient.isList && model.list(of: recipient) != nil ? { model.openList(of: recipient) } : nil
    }

    private var recipientsView: some View {
        WrappingHStack(models: model.recipients) { recipient in
            // Without the search a person who is removed could not come back.
            RecipientPillView(
                recipient: recipient,
                text: model.families.pillText(for: recipient),
                detail: model.pillDetail(for: recipient),
                didTap: didTap(on: recipient),
                isRemovalDimmed: areReceiverButtonsDimmed,
                // The guardians of a fixed receiver can still change, so only the way to take the receiver out is not there.
                removeDidTap: model.isCourseVisible && !model.isRecipientsDisabled ? { recipient in
                    model.didRemoveRecipient.accept(recipient)
                } : nil
            )
            // The names behind a group are for reading, so that button works on a locked page too.
            .disabled(recipient.isList ? model.looksSending : model.isReadOnly)
        }
        .readingFrame { frame in
            recipientViewHeight = frame.height
        }
    }

    private var subjectView: some View {
        HStack {
            Text("Subject", bundle: .core)
                .font(.regular16, lineHeight: .condensed)
                .foregroundColor(.textDark)
                .onTapGesture {
                    self.focusedInput = .subject
                }
                .accessibilityHidden(true)
            TextField("", text: $model.subject)
                .multilineTextAlignment(.leading)
                .font(.regular16, lineHeight: .condensed)
                .foregroundColor(.textDarkest)
                .textInputAutocapitalization(.sentences)
                .focused($focusedInput, equals: .subject)
                .submitLabel(.done)
                .accessibilityLabel(Text("Subject Input", bundle: .core))
                .accessibilityHint(Text("Enter a subject for your message", bundle: .core))
                .accessibilityIdentifier("ComposeMessage.subjectInput")
        }
        .disabled(model.isSubjectDisabled)
        .opacity(model.isSubjectDisabled ? 0.6 : 1)
        .padding(.horizontal, defaultHorizontalPaddingValue)
        .padding(.vertical, defaultVerticalPaddingValue)
    }

    private var individualView: some View {
        AUI.Toggle(isOn: $model.sendIndividual) {
            VStack(alignment: .leading, spacing: .zero) {
                Text("Send individual message to each recipient", bundle: .core)
                    .font(.regular16, lineHeight: .condensed)
                    .foregroundColor(model.isSendIndividualToggleDisabled ? .disabledGray : .textDarkest)

               if model.isSendIndividualToggleDisabled {
                   Text("You can only send individual messages over 100 recipients.", bundle: .core)
                       .font(.regular14)
                       .foregroundColor(.textDark)
               }
            }

        }
        .tint(.accentColor)
        .disabled(model.isSendIndividualToggleDisabled)
        .padding(.horizontal, defaultHorizontalPaddingValue)
        .padding(.vertical, defaultVerticalPaddingValue)
        .contentShape(Rectangle())
        .accessibilityIdentifier("ComposeMessage.individual")
    }

    @ViewBuilder
    private func bodyView(geometry: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Message", bundle: .core)
                    .font(.regular16, lineHeight: .condensed)
                    .foregroundColor(.textDark)
                    .onTapGesture {
                        self.focusedInput = .message
                    }
                    .accessibilityHidden(true)
                Spacer()
                Button {
                    model.attachmentButtonDidTap(viewController: controller)
                } label: {
                    Image.paperclipLine
                        .resizable()
                        .renderingMode(.template)
                        .foregroundColor(.textDarkest)
                        .frame(width: 24, height: 24)
                        .padding(.horizontal, defaultHorizontalPaddingValue)
                        // Nobody can press it then. If the text is always fixed, the whole part is dim already.
                        .opacity(model.isReadOnly && !model.isMessageDisabled ? RecipientPillView.dimmedOpacity : 1)
                }
                .accessibility(label: Text("Add attachment", bundle: .core))
                .accessibilityIdentifier("ComposeMessage.attachment")
            }
            .padding(.leading, defaultHorizontalPaddingValue)
            .padding(.top, defaultVerticalPaddingValue)

            AUI.UITextViewWrapper(text: $model.bodyText) { tv in
                tv.isScrollEnabled = false
                tv.textContainer.widthTracksTextView = true
                tv.textColor = .textDarkest
                tv.font = UIFont.scaledNamedFont(.regular16)
                tv.translatesAutoresizingMaskIntoConstraints = false
                tv.widthAnchor.constraint(equalToConstant: geometry.frame(in: .global).width - (2 * defaultHorizontalPaddingValue)).isActive = true
                tv.backgroundColor = .backgroundLightest
            }
            .focused($focusedInput, equals: .message)
            .padding(.horizontal, defaultHorizontalPaddingValue)
            .frame(minHeight: 60)
            .accessibilityLabel(Text("Message Input", bundle: .core))
            .accessibilityHint(Text("Write your message here", bundle: .core))
            .accessibilityIdentifier("ComposeMessage.body")
        }
        .disabled(model.isMessageDisabled)
        .opacity(model.isMessageDisabled ? 0.6 : 1)
    }

    private var includedMessages: some View {
        VStack(alignment: .leading) {
            Text("Previous messages", bundle: .core)
                .font(.regular16, lineHeight: .condensed)
                .foregroundColor(.textDark)
                .padding(.horizontal, defaultHorizontalPaddingValue)

            ForEach(model.includedMessages, id: \.id) { conversationMessage in
                separator
                    .padding(.horizontal, 4)

                messageView(for: conversationMessage)
                    .padding(.horizontal, 4)
            }
        }
        .padding(.top, 2 * defaultVerticalPaddingValue)
    }

    private func messageView(for message: ConversationMessage) -> some View {
        let isExpanded = model.isMessageExpanded(message: message)

        return VStack(spacing: 0) {
            Button {
                withAnimation {
                    model.toggleMessageExpand(message: message)
                }
            } label: {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(model.conversation?.participants.first { $0.id == message.authorID }?.name ?? "")
                                .font(.regular16)
                                .foregroundStyle(Color.textDarkest)
                                .lineLimit(1)
                            Spacer()
                            Text(message.createdAt?.dateTimeString ?? "")
                                .font(.regular14)
                                .foregroundStyle(Color.textDark)
                                .lineLimit(1)

                            withAnimation {
                                Image.arrowOpenDownLine
                                    .resizable()
                                    .frame(
                                        width: 15 * uiScale.iconScale,
                                        height: 15 * uiScale.iconScale
                                    )
                                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                                    .foregroundColor(.textDark)
                            }
                        }

                        withAnimation {
                            Text(message.body)
                                .font(.regular14)
                                .foregroundStyle(Color.textDark)
                                .multilineTextAlignment(.leading)
                                .lineLimit(isExpanded ? nil : 1)
                        }
                    }
                    if isExpanded && (!message.attachments.isEmpty || message.mediaComment != nil) {
                        AttachmentsView(attachments: message.attachments,
                                        mediaComment: message.mediaComment,
                                        didSelectAttachment: {
                            model.didSelectFile.accept(($1, $0))
                        })
                            .padding(.top, defaultVerticalPaddingValue)
                    }
                }
                .padding(.vertical, 8)
                .padding(.horizontal, defaultHorizontalPaddingValue)
            }
        }
    }

    private var attachmentsView: some View {
        ConversationAttachmentsCardView(files: model.attachments, isGone: model.isGone) { file in
            model.didSelectFile.accept((controller, file.url))
        } removeHandler: { file in
            model.didRemoveFile.accept(file)
        } retryHandler: { file in
            model.didTapRetryFile.accept(file)
        }
    }
}

#if DEBUG

struct ComposeMessageView_Previews: PreviewProvider {
    static let env = PreviewEnvironment()

    static var previews: some View {
        NavigationStack {
            ComposeMessageAssembly.makePreview(env: env)
        }
    }
}

#endif
