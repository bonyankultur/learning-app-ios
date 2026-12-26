//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import UIKit

public final class TextSubmissionViewController: UIViewController, ErrorViewController, RichContentEditorDelegate {
    // MARK: - Outlets

    @IBOutlet private weak var contentView: UIView!
    @IBOutlet private weak var keyboardSpace: NSLayoutConstraint!

    // MARK: - Properties
    public var editor: RichContentEditorViewController!
    public var keyboard: KeyboardTransitioning?
    private var assignmentID: String?
    private var courseID: String?
    private var env = AppEnvironment.shared
    private var userID: String?
    private var htmlContent = ""
    private var isHorizonApp: Bool {
        env.app != .student
    }

    private let submissionRetrialState = SubmissionRetrialState()

    // MARK: - Draft
    var drafts = TextDraftStore()
    /// The person who writes. Another account can be open when an answer comes.
    private var owner: LoginSession?
    private var savedHTML: String?
    /// False until the editor has had a text. Before that, an empty editor only means that it still loads.
    private var hasHadText = false
    private var canSubmit = false
    private var isUploading = false
    /// The text has arrived, or the person has deleted it. So nothing saves it any more.
    private var isFinished = false
    private var waitingSave: DispatchWorkItem?
    private var draftPlace: TextDraftStore.Place? {
        guard !isHorizonApp, let assignmentID, let userID else { return nil }
        return .init(kind: .handIn, assignmentID: assignmentID, userID: userID)
    }

    // MARK: - Public Properties
    public var didSetHtmlContent: ((String) -> Void) = { _ in}

    public static func create(env: AppEnvironment, courseID: String, assignmentID: String, userID: String) -> TextSubmissionViewController {
        let controller = loadFromStoryboard()
        controller.assignmentID = assignmentID
        controller.courseID = courseID
        controller.userID = userID
        controller.env = env
        controller.owner = env.root.sessionOnScreen
        controller.editor = RichContentEditorViewController
            .create(env: env, context: .course(courseID), uploadTo: .myFiles)
        return controller
    }

    public static func create(htmlContent: String, courseID: String) -> TextSubmissionViewController {
        let controller = loadFromStoryboard()
        controller.courseID = courseID
        controller.editor = RichContentEditorViewController.create(env: .shared, context: .course(courseID), uploadTo: .myFiles)
        controller.htmlContent = htmlContent
        return controller
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundLightest
        title = String(localized: "Text Entry", bundle: .core)

        navigationController?.navigationBar.useModalStyle()
        addNavBarButtons()
        editor.delegate = self
        editor.placeholder = String(localized: "Write...", bundle: .core, comment: "Text submission editor placeholder")
        editor.a11yLabel = String(localized: "Submission text", bundle: .core, comment: "Text submission editor accessibility label")
        editor.webView.scrollView.layer.masksToBounds = false
        embed(editor, in: contentView)

        if htmlContent.isNotEmpty, isHorizonApp {
            editor.setHTML(htmlContent)
        }
        openDraft()
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        keyboard = KeyboardTransitioning(view: view, space: keyboardSpace)
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveDraft()
    }

    /// The editor calls this after each change, and also when only the cursor moves.
    public func rce(_ editor: RichContentEditorViewController, canSubmit: Bool) {
        navigationItem.rightBarButtonItem?.isEnabled = canSubmit
        self.canSubmit = canSubmit
        if canSubmit { hasHadText = true }
        saveDraftSoon()
    }

    public func rce(_ editor: RichContentEditorViewController, isUploading: Bool) {
        self.isUploading = isUploading
    }

    public func rce(_ editor: RichContentEditorViewController, didError error: Error) {
        showError(error)
    }

    private func addNavBarButtons() {
        if isHorizonApp {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: String(localized: "Done", bundle: .core),
                style: .plain,
                target: self,
                action: #selector(sendHTMLContent)
            )
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                title: String(localized: "Cancel", bundle: .core),
                style: .plain,
                target: self,
                action: #selector(horizonCancel)
            )
        } else {
            let submitButton = UIBarButtonItem(
                title: String(localized: "Submit", bundle: .core),
                style: .plain,
                target: self,
                action: #selector(submit)
            )
            submitButton.accessibilityIdentifier = "TextSubmission.submitButton"
            submitButton.isEnabled = false
            navigationItem.rightBarButtonItem = submitButton
            let cancelButton = UIBarButtonItem(
                title: String(localized: "Cancel", bundle: .core),
                style: .plain,
                target: self,
                action: #selector(cancel)
            )
            cancelButton.accessibilityIdentifier = "screen.dismiss"
            navigationItem.leftBarButtonItem = cancelButton
        }
    }

    @objc private func sendHTMLContent() {
        editor.getHTML { [weak self] html in
            guard let self else {
                return
            }
            didSetHtmlContent(html)
            env.router.dismiss(self)
        }
    }

    @objc private func horizonCancel() {
        didSetHtmlContent(htmlContent)
        env.router.dismiss(self)
    }

    @objc func submit() {
        guard let courseID, let assignmentID, let userID else {
            return
        }
        editor.getHTML { [weak self] (html: String) in
            guard let self else { return }
            guard !html.isEmpty else {
                // The button is only active with a text, so the web page of the editor has ended. The kept text comes back with a new one.
                editor.loadAgain()
                return showAlert(
                    title: String(localized: "The text was not submitted", bundle: .core),
                    message: String(localized: "Check the text and try again.", bundle: .core)
                )
            }
            // The answer can stay away, or the app can end before it.
            keepDraft(html)
            CreateSubmission(
                context: .course(courseID),
                assignmentID: assignmentID,
                userID: userID,
                submissionType: .online_text_entry,
                body: html
            )
            .settingRetrialState(submissionRetrialState)
            .fetch(environment: self.env, { (_, _, error) in
                performUIUpdate {
                    if let error = error {
                        self.showError(error)
                    } else {
                        self.deleteDraft()
                        self.dismiss(animated: true, completion: nil)
                    }
                }
            })
        }
    }
}

// MARK: - Draft

extension TextSubmissionViewController: KeepsUnsentWork {

    var keepsUnsentWork: Bool {
        !hasHadText || (savedHTML != nil && waitingSave == nil && !isUploading)
    }

    private func openDraft() {
        guard let draftPlace, let owner else { return }
        NotificationCenter.default.addObserver(
            self, selector: #selector(saveDraft), name: UIApplication.willResignActiveNotification, object: nil
        )
        guard let html = drafts.text(at: draftPlace, of: owner) else { return }
        savedHTML = html
        editor.setHTML(html)
    }

    /// Not after a pause but while the person writes, so that a phone that goes out takes one second at most.
    private func saveDraftSoon() {
        guard draftPlace != nil, hasHadText, !isFinished, waitingSave == nil else { return }
        let save = DispatchWorkItem { [weak self] in self?.saveDraft() }
        waitingSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: save)
    }

    @objc private func saveDraft() {
        waitingSave?.cancel()
        guard draftPlace != nil, hasHadText, !isFinished else { return waitingSave = nil }
        // The page can close before the editor answers.
        editor.getHTML { [self] html in
            waitingSave = nil
            keepDraft(html)
        }
    }

    private func keepDraft(_ html: String) {
        // After a logout nothing of this person may come back to the phone.
        guard let draftPlace, let owner, !isFinished, owner == env.root.sessionOnScreen || LoginSession.sessions.contains(owner) else { return }
        if editor.isKnownEmpty {
            // The person has taken the whole text away.
            guard hasHadText else { return }
            savedHTML = nil
            hasHadText = false
            editor.remember("")
            return drafts.remove(at: draftPlace, of: owner)
        }
        // An editor that still loads or does not answer gives an empty text too.
        guard !html.isEmpty, html != savedHTML else { return }
        savedHTML = drafts.save(html, at: draftPlace, of: owner) ? html : nil
        editor.remember(html)
    }

    private func deleteDraft() {
        isFinished = true
        waitingSave?.cancel()
        guard let draftPlace, let owner else { return }
        drafts.remove(at: draftPlace, of: owner)
    }

    @objc func cancel() {
        guard canSubmit || isUploading else {
            // An editor that has not loaded yet has said nothing about the text, so an older draft stays.
            if editor.isKnownEmpty { deleteDraft() }
            return env.router.dismiss(self)
        }
        let alert = UIAlertController(
            title: String(localized: "Save this text as a draft?", bundle: .core),
            message: nil,
            preferredStyle: .alert
        )
        alert.addAction(AlertAction(String(localized: "Save Draft", bundle: .core), style: .default) { [weak self] _ in
            self?.closeWithDraft()
        })
        alert.addAction(AlertAction(String(localized: "Delete", bundle: .core), style: .destructive) { [weak self] _ in
            guard let self else { return }
            deleteDraft()
            env.router.dismiss(self)
        })
        alert.addAction(AlertAction(String(localized: "Continue Writing", bundle: .core), style: .cancel))
        env.router.show(alert, from: self, options: .modal())
    }

    private func closeWithDraft() {
        editor.getHTML { [weak self] html in
            guard let self else { return }
            keepDraft(html)
            guard savedHTML != nil else {
                return showAlert(title: String(localized: "The draft could not be saved", bundle: .core), message: nil)
            }
            env.router.dismiss(self)
        }
    }
}
