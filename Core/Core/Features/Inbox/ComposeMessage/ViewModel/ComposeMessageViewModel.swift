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

import Combine
import CombineExt
import CombineSchedulers
import UIKit

final class ComposeMessageViewModel: ObservableObject {
    // MARK: - Outputs
    @Published public private(set) var recipients: [Recipient] = []
    @Published public var isFilePickerVisible: Bool = false
    @Published public var isImagePickerVisible: Bool = false
    @Published public var isTakePhotoVisible: Bool = false
    @Published public var isAudioRecordVisible: Bool = false
    @Published public private(set) var state: ScreenState = .data

    @Published public private(set) var isContextDisabled: Bool = false
    @Published public private(set) var isRecipientsDisabled: Bool = false
    @Published public private(set) var isSubjectDisabled: Bool = false
    @Published public private(set) var isMessageDisabled: Bool = false
    @Published public private(set) var isIndividualDisabled: Bool = false
    @Published public private(set) var isSendIndividualToggleDisabled: Bool = false
    @Published public private(set) var isBulkMessagingEnforcedBasedOnStudentAccessRestriction: Bool = false
    @Published public var isShowingErrorDialog = false
    @Published var isShowingSendAgainDialog = false
    @Published private(set) var searchedRecipients: [Recipient] = []
    @Published public private(set) var expandedIncludedMessageIds = [String]()

    public let title = String(localized: "[No Subject]", bundle: .core)
    public var sendButtonActive: Bool {
        !recipients.isEmpty
        && (hasText || !attachments.isEmpty || isForward)
        && attachments.allSatisfy { $0.isUploaded }
    }
    /// The forwarded message is the reason to write, so it needs no text of the person. A reply includes messages too, but it needs one.
    private var isForward: Bool {
        if case .forward = messageType { true } else { false }
    }
    /// The app puts the signature into the text by itself. So a text with only the signature is not written yet.
    private var hasText: Bool {
        let text = bodyText.trimmed()
        return !text.isEmpty && text != insertedSignature
    }

    private(set) var alwaysShowRecipients: Bool = false

    /// False for an answer in a conversation that belongs to no course. An empty row that is locked says nothing, and without a course
    /// there are no other people to choose.
    var isCourseVisible: Bool {
        selectedContext != nil || !isContextDisabled
    }

    // MARK: - Inputs
    public let didTapSend = PassthroughRelay<WeakViewController>()
    public let didTapCancel = PassthroughRelay<WeakViewController>()
    public let didSelectRecipient = PassthroughRelay<Recipient>()
    public let didRemoveRecipient = PassthroughRelay<Recipient>()
    public var selectedRecipients = CurrentValueSubject<[Recipient], Never>([])
    public var didSelectFile = PassthroughRelay<(WeakViewController, URL?)>()
    public let didRemoveFile = PassthroughRelay<File>()
    public let didTapRetryFile = PassthroughRelay<File>()

    // MARK: - Inputs / Outputs
    @Published var textRecipientSearch = ""
    @Published public var sendIndividual: Bool = false
    @Published public var bodyText: String = ""
    @Published public var subject: String = ""
    @Published public var selectedContext: RecipientContext?
    @Published public var conversation: Conversation?
    @Published public var includedMessages: [ConversationMessage] = []
    @Published public var attachments: [File] = []
    @Published public var isShowingCancelDialog = false
    @Published var showSearchRecipientsView: Bool = false
    public let confirmAlert = ConfirmationAlertViewModel(
        title: String(localized: "Unsaved Changes", bundle: .core),
        message: String(localized: "You have unsaved changes in your message. If you leave now, your current message will be lost.", bundle: .core),
        cancelButtonTitle: String(localized: "Continue Writing", bundle: .core),
        confirmButtonTitle: String(localized: "Discard", bundle: .core),
        isDestructive: true
    )

    let errorAlert = ConfirmationAlertViewModel(
        title: String(localized: "Oops!", bundle: .core),
        message: String(localized: "This message could not be sent. Tap to try again.", bundle: .core),
        cancelButtonTitle: String(localized: "Back to editing", bundle: .core),
        confirmButtonTitle: String(localized: "Retry", bundle: .core),
        isDestructive: false
    )
    let sendAgainAlert = ConfirmationAlertViewModel(
        title: String(localized: "The message may already have been sent.", bundle: .core),
        message: String(localized: "Send it again?", bundle: .core),
        cancelButtonTitle: String(localized: "Cancel", bundle: .core),
        confirmButtonTitle: String(localized: "Send Again", bundle: .core)
    )
    @Published var isShowingNotReachedAlert = false
    private(set) var notReachedAlert = ErrorAlertViewModel()
    let env: AppEnvironment

    // MARK: - Private
    private var initialMessageProperties = ComposeMessageProperties()
    private var changedMessageProperties = ComposeMessageProperties()
    public let didTapRetry = PassthroughRelay<WeakViewController>()
    private var viewController  = WeakViewController()
    private var subscriptions = Set<AnyCancellable>()
    private let interactor: ComposeMessageInteractor
    private let recipientInteractor: RecipientInteractor
    private let settingsInteractor: InboxSettingsInteractor
    private let studentAccessInteractor: StudentAccessInteractor
    private let avPermissionViewModel: AVPermissionViewModel
    private let scheduler: AnySchedulerOf<DispatchQueue>
    private var messageType: ComposeMessageOptions.MessageType
    private var allRecipients = CurrentValueSubject<[Recipient], Never>([])
    private var autoTeacherSelect: Bool = false
    private var teachersOfStudentID: String?
    private var autoSelectAllRecipients: Bool = false
    private var teacherOnly: Bool = false
    private var sendIndividualToggleLastValue: Bool = false
    private let maxRecipientCount = 100
    private var insertedSignature = ""
    private let playSuccess: () -> Void
    /// What this page has tried to send without a clear answer.
    private var openAttempts: [SendAttempt] = []
    private var lastSentAt: Date?
    private var sendAgainAnswer: AnyCancellable?
    /// The app can change to another account while this page is open, for example for a download at night.
    private let sender: String?
    private var swipeGuard: ComposeMessageSwipeGuard?

    // MARK: Public interface
    public init(
        options: ComposeMessageOptions,
        interactor: ComposeMessageInteractor,
        scheduler: AnySchedulerOf<DispatchQueue> = .main,
        recipientInteractor: RecipientInteractor,
        inboxSettingsInteractor: InboxSettingsInteractor,
        studentAccessInteractor: StudentAccessInteractor,
        env: AppEnvironment,
        playSuccess: @escaping () -> Void = { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    ) {
        self.interactor = interactor
        self.scheduler = scheduler
        self.messageType = options.messageType
        self.recipientInteractor = recipientInteractor
        self.settingsInteractor = inboxSettingsInteractor
        self.studentAccessInteractor = studentAccessInteractor
        self.avPermissionViewModel = .init()
        self.env = env
        self.sender = env.currentSession?.uniqueID
        self.playSuccess = playSuccess
        setIncludedMessages(messageType: options.messageType)
        setOptionItems(options: options)

        setupOutputBindings()
        setupInputBindings()
        bindSearchRecipients()
        bindStudentAccessRestriction()
    }

    private func getRecipients() {
        recipientInteractor
            .getRecipients(by: selectedContext?.context, qualifier: nil, env: env)
            .map { [selectedRecipients] values in
                values.filter { recipient in
                    !selectedRecipients.value.contains(where: { selectedRecipient in recipient == selectedRecipient })
                }
            }
            .sink { [weak self] result in
                guard let self else { return }

                allRecipients.send(result)

                if autoSelectAllRecipients {
                    autoSelectAllRecipients = false
                    initialMessageProperties.recipients = result
                    selectedRecipients.send(result)
                }
            }
            .store(in: &subscriptions)

        if autoTeacherSelect, let studentID = teachersOfStudentID, let context = selectedContext?.context {
            StudentTeachersInteractor(env: env)
                .teachers(ofStudent: studentID, inCourse: context.id)
                // After a failed request the parent chooses the teacher. All teachers would be a wrong guess.
                .sink(receiveCompletion: { _ in }, receiveValue: { [weak self] result in
                    // The parent did not choose these teachers, so they are no unsaved change.
                    self?.initialMessageProperties.recipients = result.teachers
                    self?.selectedRecipients.send(result.teachers)
                })
                .store(in: &subscriptions)
        } else if autoTeacherSelect {
            recipientInteractor
                .getRecipients(by: selectedContext?.context, qualifier: .teachers, env: env)
                .sink { [weak self] result in
                    self?.initialMessageProperties.recipients = result
                    self?.selectedRecipients.send(result)
                }
                .store(in: &subscriptions)
        }
    }

    private func bindSearchRecipients() {
        Publishers.CombineLatest($textRecipientSearch.removeDuplicates(), allRecipients)
            .filter { (text, recipients) in
                text.trimmingCharacters(in: .whitespaces).count >= 3 && !recipients.isEmpty
            }
            .map { (text, recipients) in
                recipients.filter { $0.displayName.lowercased().contains(text.lowercased()) }
            }
            .assign(to: &$searchedRecipients)

        $searchedRecipients
            .map { !$0.isEmpty }
            .assign(to: &$showSearchRecipientsView)

        $textRecipientSearch
            .sink { [weak self] text in
                self?.searchedRecipients = text.count >= 3 ? (self?.searchedRecipients ?? []) : []
            }
            .store(in: &subscriptions)
    }

    /// A swipe closes the page as "Cancel" does: at once if nothing is written, and else after the same question.
    func pageDidAppear(_ viewController: WeakViewController) {
        let page = viewController.value.navigationController ?? viewController.value
        guard page.presentingViewController != nil else { return }
        // The way that opened the page can have forbidden the swipe, and then nobody would ask either.
        page.isModalInPresentation = false
        swipeGuard = ComposeMessageSwipeGuard(
            canClose: { [weak self] in self?.canCloseAtOnce ?? true },
            didTryToClose: { [weak self] in
                // While the message is being sent, the page goes away by itself.
                guard self?.state == .data else { return }
                self?.didTapCancel.accept(viewController)
            }
        )
        page.presentationController?.delegate = swipeGuard
    }

    var canCloseAtOnce: Bool { state == .data && !didApplyChanges() }

    // This func to hide the filer list recipients when tap on any place
    func clearSearchedRecipients() {
        searchedRecipients = []
    }

    func courseSelectButtonDidTap(viewController: WeakViewController) {
        env.router.show(
            InboxCoursePickerAssembly
                .makeInboxCoursePickerViewController(env: env, selected: selectedContext) { [weak self] course in
                    self?.courseDidSelect(selectedContext: course, viewController: viewController)
                },
            from: viewController
        )
    }

    func courseDidSelect(selectedContext: RecipientContext?, viewController: WeakViewController) {
        self.selectedContext = selectedContext
        selectedRecipients.value.removeAll()

        if let context = selectedContext?.context, autoTeacherSelect {
            selectedRecipients.send([.init(id: "\(context.canvasContextID)_teachers", name: String(localized: "Teachers", bundle: .core), avatarURL: nil)])
        }
        getRecipients()
        closeCourseSelectorDelayed(viewController)
    }

    func addRecipientButtonDidTap(viewController: WeakViewController) {
        guard let context = selectedContext else { return }
        let addressbook = AddressBookAssembly.makeAddressbookRoleViewController(
            recipientContext: context,
            teacherOnly: teacherOnly,
            didSelectRecipient: didSelectRecipient,
            selectedRecipients: selectedRecipients,
            env: env
        )
        env.router.show(addressbook, from: viewController, options: .modal(.automatic, isDismissable: false, embedInNav: true, addDoneButton: false, animated: true))
    }

    func attachmentButtonDidTap(viewController: WeakViewController) {
        showAttachmentTypePicker(viewController: viewController)
    }

    func addFiles(urls: [URL]) {
        urls.forEach { url in
            if url.startAccessingSecurityScopedResource() {
                addFile(url: url)
            }
        }
    }

    func addFile(url: URL) {
        isImagePickerVisible = false
        isTakePhotoVisible = false
        isFilePickerVisible = false
        isAudioRecordVisible = false

        interactor.addFile(url: url)
    }

    func addFile(file: File) {
        interactor.addFile(file: file)
    }

    func isMessageExpanded(message: ConversationMessage) -> Bool {
        expandedIncludedMessageIds.contains(where: { $0 == message.id })
    }

    func toggleMessageExpand(message: ConversationMessage) {
        if isMessageExpanded(message: message) {
            expandedIncludedMessageIds.removeAll(where: { $0 == message.id })
        } else {
            expandedIncludedMessageIds.append(message.id)
        }
    }

    private func showAttachmentTypePicker(viewController: WeakViewController) {
        let sheet = BottomSheetPickerViewController.create()
        sheet.title = String(localized: "Select Attachment Type", bundle: .core)

        sheet.addAction(
            image: .documentLine,
            title: String(localized: "Upload file", bundle: .core),
            accessibilityIdentifier: nil
        ) { [weak self] in
            self?.isFilePickerVisible = true
        }
        sheet.addAction(
            image: .imageLine,
            title: String(localized: "Upload photo", bundle: .core),
            accessibilityIdentifier: nil
        ) { [weak self] in
            self?.isImagePickerVisible = true
        }
        sheet.addAction(
            image: .cameraLine,
            title: String(localized: "Take photo", bundle: .core),
            accessibilityIdentifier: nil
        ) { [weak self] in
            self?.avPermissionViewModel.performAfterCameraPermission(from: viewController) {
                self?.isTakePhotoVisible = true
            }
        }
        sheet.addAction(
            image: .audioLine,
            title: String(localized: "Record audio", bundle: .core),
            accessibilityIdentifier: nil
        ) { [weak self] in
            self?.avPermissionViewModel.performAfterMicrophonePermission(from: viewController) {
                self?.isAudioRecordVisible = true
            }
        }
        sheet.addAction(
            image: .folderLine,
            title: String(localized: "Attach from Canvas files", bundle: .core),
            accessibilityIdentifier: nil
        ) { [weak self] in
            guard let self, let top = env.window?.rootViewController?.topMostViewController() else { return }

            let picker = AttachmentPickerAssembly.makeCanvasFilePicker(router: env.router, onSelect: addFile)
            let controller = CoreHostingController(picker, env: env)

            env.router.show(controller, from: top, options: .modal(isDismissable: true, embedInNav: true))
        }

        env.router.show(sheet, from: viewController, options: .modal())
    }

    // MARK: Private helpers

    private func setupOutputBindings() {
        didSelectRecipient
            .sink { [weak self] recipient in
                if self?.selectedRecipients.value.contains(recipient) == true {
                    self?.didRemoveRecipient.accept(recipient)
                } else {
                    self?.selectedRecipients.value.append(recipient)
                    self?.allRecipients.value.removeAll { $0 == recipient }
                }
            }
            .store(in: &subscriptions)

        didRemoveRecipient
            .sink { [weak self] recipient in
                self?.allRecipients.value.append(recipient)
                self?.selectedRecipients.value.removeAll { $0 == recipient }
                UIAccessibility.announce(String(localized: "Removed successfully", bundle: .core))
            }
            .store(in: &subscriptions)

        selectedRecipients
            .assign(to: &$recipients)

        interactor.attachments
            .assign(to: &$attachments)

        $recipients
            .map { [maxRecipientCount] in
                $0.flatMap { $0.ids }.count > maxRecipientCount
            }
            // Without this each new receiver turned off what the person had chosen, and then the receivers saw each other.
            .removeDuplicates()
            .sink { [weak self] isExceedRecipientLimit in
                guard let self else {
                    return
                }
                self.isSendIndividualToggleDisabled = isExceedRecipientLimit
                if isExceedRecipientLimit {
                    self.sendIndividualToggleLastValue = self.sendIndividual
                    self.sendIndividual = true
                } else {
                    self.sendIndividual = sendIndividualToggleLastValue
                }
            }
            .store(in: &subscriptions)

        settingsInteractor.signature
            // If the signature is not returned within 3 seconds, we won't insert it, as per product decision.
            // It might be confusing for users with bad network connection if the body changed while they are already editing.
            .timeout(.seconds(3), scheduler: DispatchQueue.main)
            .sink { [weak self] (useSignature, signature) in
                if useSignature, let signature, signature.isNotEmpty {
                    let text = "\n\n---\n\(signature)"
                    self?.insertedSignature = text.trimmed()
                    self?.initialMessageProperties.message.append(text)
                    self?.bodyText.append(text)
                }
            }
            .store(in: &subscriptions)
    }

    private func setOptionItems(options: ComposeMessageOptions) {
        let disabledFields = options.disabledFields
        self.isContextDisabled = disabledFields.contextDisabled
        self.isRecipientsDisabled = disabledFields.recipientsDisabled
        self.isSubjectDisabled = disabledFields.subjectDisabled
        self.isMessageDisabled = disabledFields.messageDisabled
        self.isIndividualDisabled = disabledFields.individualDisabled

        let fieldContents = options.fieldContents
        self.selectedContext = fieldContents.selectedContext

        self.selectedRecipients.value = fieldContents.selectedRecipients
        self.subject = fieldContents.subjectText
        self.bodyText = fieldContents.bodyText
        let extras = options.extras
        self.autoTeacherSelect = extras.autoTeacherSelect
        self.teachersOfStudentID = extras.teachersOfStudentID
        self.alwaysShowRecipients = extras.alwaysShowRecipients
        self.teacherOnly = extras.teacherOnly
        self.autoSelectAllRecipients = extras.selectAllRecipientsInitially
        // Set initial Message Values so can check if there are any changes or not
        initialMessageProperties.courseName = selectedContext?.name
        initialMessageProperties.recipients = fieldContents.selectedRecipients
        initialMessageProperties.message = bodyText
        initialMessageProperties.subject = subject

        getRecipients()
    }

    private func setIncludedMessages(messageType: ComposeMessageOptions.MessageType) {
        switch messageType {
        case .new:
            conversation = nil
        case .reply(let conversation, let message):
            self.conversation = conversation
            if let message {
                includedMessages = conversation.messages
                    .filter { $0.createdAt ?? Date() <= message.createdAt ?? Date() || $0.id == message.id }
            } else {
                includedMessages = conversation.messages
            }
        case .replyAll(let conversation, let message):
            self.conversation = conversation
            if let message {
                includedMessages = conversation.messages
                    .filter { $0.createdAt ?? Date() <= message.createdAt ?? Date() || $0.id == message.id }
            } else {
                includedMessages = conversation.messages
            }
        case .forward(let conversation, let message):
            if let message {
                includedMessages = [message]
            } else {
                includedMessages = conversation.messages
            }
            self.conversation = conversation
        }
    }

    private func closeCourseSelectorDelayed(_ viewController: WeakViewController) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if let navController = viewController.value.navigationController {
                navController.popViewController(animated: true)
            }
        }
    }

    /// A conversation can belong to no course. Canvas needs none for an answer, and if it refuses a message, the person hears it.
    private func messageParameters() -> MessageParameters {
        let recipientIDs = Array(Set(recipients.flatMap { $0.ids }))

        // Canvas refuses a message without a text, also if it has a file, and spaces are no text for it. The button to send is active
        // without a text only for a forwarded message or if there is a file.
        var body = bodyText
        if !hasText {
            let content = isForward
                ? String(localized: "[Forwarded message]", bundle: .core)
                : String(localized: "[Attached file]", bundle: .core)
            let signature = bodyText.trimmed().nilIfEmpty
            body = [content, signature].compactMap { $0 }.joined(separator: "\n\n")
        }

        if subject.isEmpty {
            subject = title
        }
        /// `bulkMessage` refers to:
        /// 1. Sending a message to a group or individuals.
        /// 2. Setting it to true if you are sending a message to more than 100 recipients.
        let isExceedsRecipientsLimit = recipientIDs.count > maxRecipientCount
        let bulkMessage = isExceedsRecipientsLimit || isBulkMessagingEnforcedBasedOnStudentAccessRestriction || sendIndividual

        return MessageParameters(
            subject: subject,
            body: body,
            recipientIDs: recipientIDs,
            attachmentIDs: attachments.compactMap { $0.id },
            context: selectedContext?.context,
            conversationID: conversation?.id,
            bulkMessage: bulkMessage,
            includedMessages: includedMessages.map { $0.id }
        )
    }

    private func setupInputBindings() {
        didTapCancel
            .handleEvents(receiveOutput: { [weak self] viewController in
                guard let self else {
                    return
                }
                if self.didApplyChanges() {
                    self.isShowingCancelDialog = true
                } else {
                    self.env.router.dismiss(viewController)
                }
            })
            // Only the last question counts, or one press would do it several times.
            .map { [confirmAlert] value in
                confirmAlert.userConfirmation().map { value }
            }
            .switchToLatest()
            .sink { [weak self] viewController in
                self?.interactor.cancel()
                self?.env.router.dismiss(viewController)
            }
            .store(in: &subscriptions)

        didTapSend
            .sink { [weak self] viewController in self?.sendOnce(from: viewController) }
            .store(in: &subscriptions)
        didSelectFile.sink(receiveCompletion: { _ in }, receiveValue: { [weak self] (controller, url) in
            guard let url, let self else { return }
            self.env.router.route(
                to: url.appendingQueryItems(.init(name: "canEdit", value: "false")),
                from: controller,
                options: .modal(isDismissable: true, embedInNav: true, addDoneButton: true)
            )
        })
        .store(in: &subscriptions)

        didRemoveFile
            .sink { [weak self] file in
                self?.interactor.removeFile(file: file)
            }
            .store(in: &subscriptions)

        didTapRetryFile
            .sink { [weak self] file in
                self?.interactor.retry(file: file)
            }
            .store(in: &subscriptions)

        didTapRetry
            .handleEvents(receiveOutput: { [weak self] _ in
                self?.isShowingErrorDialog = true
            })
            .map { [errorAlert] value in
                errorAlert.userConfirmation().map { value }
            }
            .switchToLatest()
            .sink { [weak self] viewController in
                self?.didTapSend.accept(viewController)
            }
            .store(in: &subscriptions)
    }

    private func bindStudentAccessRestriction() {
        studentAccessInteractor
            .isRestricted()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isRestricted in
                // Enforcing bulk messaging only for Teacher app, because we want to NOT enforce it for Student/Parent apps at the moment.
                // We assume restricted Students won't even be able to message other Students.
                self?.isBulkMessagingEnforcedBasedOnStudentAccessRestriction = isRestricted && self?.env.app == .teacher
            }
            .store(in: &subscriptions)
    }

    // MARK: Send

    private var isAnswer: Bool {
        switch messageType {
        case .reply, .replyAll: true
        // In the old conversation Canvas gives a forwarded message to nobody, or it lets the new person into the conversation.
        case .new, .forward: false
        }
    }

    /// Canvas would take the same message a second time. So after an attempt without a clear answer the app first asks what is there.
    private func sendOnce(from viewController: WeakViewController) {
        let parameters = messageParameters()
        self.viewController = viewController
        state = .loading
        if openAttempts.isEmpty {
            send(parameters)
        } else {
            look(for: parameters, isSecondLook: false)
        }
    }

    private func look(for parameters: MessageParameters, isSecondLook: Bool) {
        guard isSenderLoggedIn else { return didFailSendingMessage() }

        let attempts = openAttempts
        interactor
            .outcomes(of: attempts)
            .map { Result<[SendAttempt.Outcome], Error>.success($0) }
            .catch { Just(.failure($0)) }
            .receive(on: scheduler)
            .sink { [weak self] result in
                switch result {
                case .success(let outcomes) where outcomes.count == attempts.count:
                    self?.sendAgain(parameters, after: zip(attempts, outcomes).map { ($0, $1) }, isSecondLook: isSecondLook)
                case .failure(let error) where SendAttempt.neverLeft(error, seconds: 0):
                    // Without a network nothing can be sent either.
                    self?.didFailSendingMessage()
                default:
                    self?.askToSendAgain(parameters)
                }
            }
            .store(in: &subscriptions)
    }

    private func sendAgain(
        _ parameters: MessageParameters,
        after attempts: [(attempt: SendAttempt, outcome: SendAttempt.Outcome)],
        isSecondLook: Bool
    ) {
        // The server can still be at work after the phone has lost the connection, longest on a message to each of many receivers.
        let isServerDone = lastSentAt.map { Clock.now.timeIntervalSince($0) > 120 } ?? true
        let notThere = attempts.filter { $0.outcome == .notSent }
        if !isServerDone, notThere.isNotEmpty {
            if notThere.contains(where: { $0.attempt.parameters.bulkMessage }) { return askToSendAgain(parameters) }
            if !isSecondLook { return lookAgainLater(for: parameters) }
        }

        var outcomeOfSame: SendAttempt.Outcome = .notSent
        for (attempt, outcome) in attempts {
            if attempt.isSame(as: parameters, isAnswer: isAnswer) {
                outcomeOfSame = outcome
            } else if outcome != .notSent {
                // The person has changed the message since then, and the older one has arrived.
                return askToSendAgain(parameters)
            }
        }
        switch outcomeOfSame {
        case .notSent: send(parameters)
        case .sent: didSendMessage(viewController: viewController)
        case .missing(let recipientIDs):
            let rest = parameters.to(recipientIDs)
            if isServerDone {
                send(rest, isRest: true)
            } else {
                askToSendAgain(rest, isRest: true)
            }
        case .unclear: askToSendAgain(parameters)
        }
    }

    private func lookAgainLater(for parameters: MessageParameters) {
        Just(())
            .delay(for: .seconds(5), scheduler: scheduler)
            .sink { [weak self] in self?.look(for: parameters, isSecondLook: true) }
            .store(in: &subscriptions)
    }

    private func askToSendAgain(_ parameters: MessageParameters, isRest: Bool = false) {
        state = .data
        // The old question ends here, or one press would send once for each question.
        sendAgainAnswer = sendAgainAlert
            .userConfirmation()
            .sink { [weak self] in
                self?.state = .loading
                self?.send(parameters, isRest: isRest)
            }
        sendAgainAlert.message = isRest
            ? String(localized: "Send it again to \(names(of: parameters.recipientIDs))?", bundle: .core)
            : String(localized: "Send it again?", bundle: .core)
        isShowingSendAgainDialog = false
        // The page sees only the last value of one turn, and then an open question would stay as it is.
        scheduler.schedule { [weak self] in self?.isShowingSendAgainDialog = true }
    }

    /// - parameters:
    ///   - isRest: The attempt for all receivers is an open one already, and it also finds this one.
    private func send(_ parameters: MessageParameters, isRest: Bool = false) {
        guard isSenderLoggedIn else { return didFailSendingMessage() }

        let attempt = SendAttempt(parameters: parameters, isAnswer: isAnswer, startedAt: Clock.now)
        lastSentAt = attempt.startedAt
        let request = isAnswer
            ? interactor.addConversationMessage(parameters: parameters)
            : interactor.createConversation(parameters: parameters)

        request
            .receive(on: scheduler)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self, case .failure(let error) = completion else { return }
                    // For the others the message is there already. So a new try would only get the same answer again.
                    if isRest, error.isBadRequest { return showNotReached(parameters.recipientIDs) }

                    let isKnown = openAttempts.contains { $0.isSame(as: parameters, isAnswer: attempt.isAnswer) }
                    let seconds = Clock.now.timeIntervalSince(attempt.startedAt)
                    if !isRest, !isKnown, SendAttempt.canHaveArrived(after: error, seconds: seconds) {
                        openAttempts.append(attempt)
                    }
                    didFailSendingMessage()
                },
                receiveValue: { [weak self] _ in
                    guard let self else { return }
                    didSendMessage(viewController: viewController)
                }
            )
            .store(in: &subscriptions)
    }

    private var isSenderLoggedIn: Bool { sender == env.currentSession?.uniqueID }

    /// Canvas leaves out a person to whom this one may not write.
    private func showNotReached(_ recipientIDs: [String]) {
        notReachedAlert = ErrorAlertViewModel(
            title: String(localized: "The message was not sent to everybody", bundle: .core),
            message: String(localized: "It was not possible to send it to \(names(of: recipientIDs)).", bundle: .core)
        )
        state = .data
        isShowingNotReachedAlert = true
    }

    /// Three names, and then only how many others there are.
    private func names(of recipientIDs: [String]) -> String {
        let known = allRecipients.value + selectedRecipients.value
        let people = recipientIDs
            .compactMap { id in known.first { $0.ids == [id] } ?? known.first { $0.ids.contains(id) } }
            .reduce(into: [Recipient]()) { if !$0.contains($1) { $0.append($1) } }
        let names = people.map(\.displayName)
        let shown = names.prefix(3).joined(separator: ", ")
        let rest = names.count - 3
        return rest > 0
            ? String(localized: "\(shown) and \(rest) more", bundle: .core, comment: "Names of people, and how many others")
            : ListFormatter.localizedString(byJoining: names)
    }

    func didReadNotReachedAlert() {
        env.router.dismiss(viewController)
    }

    private func didSendMessage(viewController: WeakViewController) {
        state = .data
        // This page closes, and the line belongs on the page that comes back.
        let page = viewController.value.presentingViewController ?? viewController.value.parent
        env.router.dismiss(viewController) { [playSuccess] in
            page?.snackBarOnScreen().showSnack(String(localized: "Message sent", bundle: .core))
            playSuccess()
        }
    }

    private func didFailSendingMessage() {
        state = .data
        Logger.shared.error("ComposeMessageView message failure")
        SchoolTelemetry.seen(.alert)
        didTapRetry.accept(viewController)
    }

    private func didApplyChanges() -> Bool {
        changedMessageProperties.subject = subject
        changedMessageProperties.message = bodyText
        changedMessageProperties.files = attachments
        changedMessageProperties.courseName = selectedContext?.name
        changedMessageProperties.recipients = selectedRecipients.value
        return changedMessageProperties != initialMessageProperties
    }
}

// MARK: - Helpers
extension ComposeMessageViewModel {
    /// Using this type to match between the initial values and the changed values to
    /// show confirmation alert or not
    fileprivate struct ComposeMessageProperties: Equatable {
        var subject = ""
        var courseName: String?
        var message = ""
        var files: [File] = []
        var recipients: [Recipient] = []
    }
}
