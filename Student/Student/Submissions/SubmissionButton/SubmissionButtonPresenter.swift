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

import SafariServices
import UIKit
import Core
import WebKit
import Lottie

protocol SubmissionButtonViewProtocol: ErrorViewController {
}

enum ArcID: Equatable {
    case pending
    case none
    case some(String)
}

class SubmissionButtonPresenter: NSObject {

    enum ButtonKind: String {
        case viewDiscussion
        case openTheQuiz
        case launchExternalTool
        case resumeQuiz
        case retakeQuiz
        case takeQuiz
        case resubmitAssignment
        case submitAssignment

        var title: String {
            switch self {
            case .viewDiscussion:
                return String(localized: "View Discussion", bundle: .student)
            case .openTheQuiz:
                return String(localized: "Open the Quiz", bundle: .student)
            case .launchExternalTool:
                return String(localized: "Launch External Tool", bundle: .student)
            case .resumeQuiz:
                return String(localized: "Resume Quiz", bundle: .student)
            case .retakeQuiz:
                return String(localized: "Retake Quiz", bundle: .student)
            case .takeQuiz:
                return String(localized: "Take Quiz", bundle: .student)
            case .resubmitAssignment:
                return String(localized: "Resubmit Assignment", bundle: .student)
            case .submitAssignment:
                return String(localized: "Submit Assignment", bundle: .student)
            }
        }

        var identifier: String {
            return rawValue
        }
    }

    var assignment: Assignment?
    let assignmentID: String
    let env: AppEnvironment
    lazy var batchID = "assignment-\(assignmentID)"
    lazy var files = uploadManager.subscribe(batchID: batchID, eventHandler: {})
    var arcID: ArcID = .pending
    weak var view: SubmissionButtonViewProtocol?
    var selectedSubmissionTypes: [SubmissionType] = []
    lazy var flags = env.subscribe(GetEnabledFeatureFlags(context: .currentUser)) {}

    private let mediaSubmissionState = SubmissionRetrialState()
    /// The answer decides what goes out. Until it comes, another press does nothing.
    private var isAskingServer = false

    init(env: AppEnvironment, view: SubmissionButtonViewProtocol, assignmentID: String) {
        self.env = env
        self.view = view
        self.assignmentID = assignmentID
        super.init()

        flags.refresh()
        NotificationCenter.default.addObserver(self, selector: #selector(handleCelebrate(_:)), name: .celebrateSubmission, object: nil)
    }

    func show(_ controller: UIViewController, completion: (() -> Void)? = nil) {
        guard let view = view as? UIViewController else { return }
        env.router.show(controller, from: view, options: .modal(), completion: completion)
    }

    func buttonKind(course: Course, assignment: Assignment, quiz: Quiz?, onlineUpload: OnlineUploadState?) -> ButtonKind? {
        if assignment.isDiscussion {
            return .viewDiscussion
        }

        if assignment.isQuizLTI {
            return .openTheQuiz
        } else if assignment.isLTIAssignment {
            return .launchExternalTool
        }

        if arcID == .pending {
            return nil
        }

        let isQuizUnlocked = (
            quiz?.id != nil &&
            quiz?.lockedForUser == false &&
            assignment.hasAttemptsLeft
        )

        let canSubmit = (
            assignment.canMakeSubmissions &&
            (assignment.isOpenForSubmissions() || isQuizUnlocked) &&
            assignment.hasAttemptsLeft &&
            course.hasStudentEnrollment &&
            onlineUpload == nil
        )
        guard canSubmit else { return nil }

        if quiz?.submission?.canResume == true {
            return .resumeQuiz
        }
        if quiz?.submission?.attemptsLeft == 0 { return nil }

        let isSubmitted = assignment.submission?.status.isSubmitted ?? false
        if assignment.quizID != nil {
            return isSubmitted
                ? .retakeQuiz
                : .takeQuiz
        }

        return isSubmitted
            ? .resubmitAssignment
            : .submitAssignment
    }

    func submitAssignment(_ assignment: Assignment, button: UIView) {
        guard assignment.canMakeSubmissions else { return }
        self.assignment = assignment
        let types = assignment.submissionTypes.filter { $0 != .student_annotation }
        let arc = arcID != .pending && arcID != .none && assignment.submissionTypes.isStudioAccepted(allowedExtensions: assignment.allowedExtensions)
        if !arc && types.count == 1, let type = types.first {
            return submitType(type, for: assignment, button: button)
        }
        let alert = SubmissionButtonAlertView.chooseTypeAlert(self, assignment: assignment, arc: arc, button: button)
        show(alert)
    }

    func submitType(_ type: SubmissionType, for assignment: Assignment, button: UIView) {
        guard let view = view as? UIViewController else { return }
        // Each page would open and send with the login of the other account.
        guard !AppEnvironment.shared.isBusyForAnotherAccount else { return sayNotPossibleNow(on: view) }
        Analytics.shared.logSubmission(.start)
        let courseID = assignment.courseID
        let attempt = assignment.upcomingAttempt

        switch type {
        case .basic_lti_launch, .external_tool:
            Analytics.shared.logSubmission(assignment.isQuizLTI ? .detail(.newQuiz) : .detail(.lti))
            LTITools(
                context: .course(courseID),
                id: assignment.externalToolContentID,
                launchType: .assessment,
                isQuizLTI: assignment.isQuizLTI,
                assignmentID: assignment.id,
                env: env
            ).presentTool(from: view, animated: true)
        case .discussion_topic:
            Analytics.shared.logSubmission(.detail(.discussion))
            guard let url = assignment.discussionTopic?.htmlURL else { return }
            env.router.route(to: url, from: view)
        case .media_recording:
            Analytics.shared.logSubmission(.phase(.selected, .mediaRecording, attempt))
            pickFiles(for: assignment, selectedSubmissionTypes: [type])
        case .online_text_entry:
            Analytics.shared.logSubmission(.phase(.selected, .textEntry, attempt))
            guard let userID = assignment.submission?.userID else { return }
            env.router.show(TextSubmissionViewController.create(
                env: env,
                courseID: courseID,
                assignmentID: assignment.id,
                userID: userID
            ), from: view, options: .modal(isDismissable: false, embedInNav: true))
        case .online_quiz:
            Analytics.shared.logSubmission(.detail(.classicQuiz))
            guard let quizID = assignment.quizID else { return }
            env.router.show(StudentQuizWebViewController.create(
                courseID: courseID,
                quizID: quizID,
                env: env
            ), from: view, options: .modal(.fullScreen, isDismissable: false, embedInNav: true))
        case .online_upload:
            Analytics.shared.logSubmission(.phase(.selected, .fileUpload, attempt))
            pickFiles(for: assignment, selectedSubmissionTypes: [type])
        case .online_url:
            Analytics.shared.logSubmission(.phase(.selected, .url, attempt))
            guard let userID = assignment.submission?.userID else { return }
            env.router.show(UrlSubmissionViewController.create(
                env: env,
                courseID: courseID,
                assignmentID: assignment.id,
                userID: userID
            ), from: view, options: .modal(.formSheet, embedInNav: true))
        case .none, .not_graded, .on_paper, .wiki_page, .student_annotation:
            break
        }
    }

    // MARK: - arc
    func submitArc(assignment: Assignment) {
        if AppEnvironment.shared.isBusyForAnotherAccount, let view = view as? UIViewController {
            return sayNotPossibleNow(on: view)
        }
        Analytics.shared.logSubmission(.phase(.selected, .studio, assignment.upcomingAttempt))
        guard case let .some(arcID) = arcID, let userID = assignment.submission?.userID else { return }
        let arc = ArcSubmissionViewController.create(environment: env, courseID: assignment.courseID, assignmentID: assignment.id, userID: userID, arcID: arcID)
        let nav = UINavigationController(rootViewController: arc)
        nav.modalPresentationStyle = .fullScreen
        show(nav)
    }

    private var isMediaRecording: Bool {
        return selectedSubmissionTypes.contains(.media_recording)
    }
}

extension SubmissionButtonPresenter: FilePickerControllerDelegate {
    func pickFiles(for assignment: Assignment, selectedSubmissionTypes: [SubmissionType]) {
        self.assignment = assignment
        self.selectedSubmissionTypes = selectedSubmissionTypes
        let filePicker = FilePickerViewController.create(env: env, batchID: isMediaRecording ? UUID.string : batchID)
        filePicker.title = String(localized: "Submission", bundle: .student)
        filePicker.cancelButtonTitle = String(localized: "Cancel Submission", bundle: .student)
        offerWays(on: filePicker, for: assignment)
        let takesOnlySound = !isMediaRecording && filePicker.sources.contains(.audio) && filePicker.utis.allSatisfy { $0.isAudio }
        filePicker.recordingName = assignment.name
        filePicker.startsWithRecorder = takesOnlySound
        filePicker.canChooseOtherFile = !isMediaRecording && !takesOnlySound
        filePicker.mediaTypes = selectedSubmissionTypes.allowedMediaTypes
        filePicker.delegate = self
        filePicker.nextAttempt = { NextAttempt(for: assignment) }
        filePicker.allowedExtensions = { assignment.allowedExtensions }
        filePicker.checksKindOfFiles = !isMediaRecording
        filePicker.askForKindsOfFiles = { [env, weak self, weak filePicker] completion in
            GetAssignment(courseID: assignment.courseID, assignmentID: assignment.id, include: [.submission])
                .fetch(environment: env, force: true) { _, _, _ in performUIUpdate {
                    if let filePicker { self?.offerWays(on: filePicker, for: assignment) }
                    completion()
                } }
        }
        // With one file the picker hands in at once, so "Send" in the recorder is the only step.
        filePicker.maxFileCount = isMediaRecording || takesOnlySound ? 1 : Int.max
        let nav = UINavigationController(rootViewController: filePicker)
        nav.modalPresentationStyle = .formSheet
        show(nav)
    }

    /// Offers only the ways that lead to a file that the assignment takes.
    private func offerWays(on filePicker: FilePickerViewController, for assignment: Assignment) {
        filePicker.utis = selectedSubmissionTypes.allowedUTIs(allowedExtensions: assignment.allowedExtensions)
        guard !isMediaRecording else {
            filePicker.sources = [.files, .library, .camera, .audio]
            return
        }
        let kinds = PhoneFileKinds(allowedExtensions: assignment.allowedExtensions)
        var sources: [FilePickerSource] = [.files]
        if !kinds.libraryTypes.isEmpty { sources.append(.library) }
        if !kinds.cameraTypes.isEmpty { sources.append(.camera) }
        if kinds.scan != nil { sources.append(.documentScan) }
        // Our Canvas has no media service, so a recording is handed in as a normal file.
        if filePicker.utis.contains(where: { $0.isAudio }), kinds.takesRecording { sources.append(.audio) }
        filePicker.sources = sources
    }

    func submit(_ controller: FilePickerViewController) {
        guard !isAskingServer, let assignment = assignment else { return }
        // The upload takes the files of the open account, and those are not the ones on this page then.
        if let file = controller.files.first, !uploadManager.isOfOpenAccount(file) {
            return sayNotPossibleNow(on: controller)
        }
        if isMediaRecording {
            submitMediaRecording(controller)
        } else if let file = controller.files.first, controller.files.contains(where: { $0.isUploaded }) {
            submitAgain(controller, file: file)
        } else {
            uploadManager.upload(batch: batchID, to: uploadContext(for: assignment))
        }
    }

    private func uploadContext(for assignment: Assignment) -> FileUploadContext {
        .submission(
            courseID: assignment.courseID,
            assignmentID: assignment.id,
            comment: nil,
            attempt: assignment.upcomingAttempt
        )
    }

    /// Uploads only the files that the server does not have.
    private func submitAgain(_ controller: FilePickerViewController, file: File) {
        guard let assignment, !isMediaRecording else { return submit(controller) }
        isAskingServer = true
        uploadManager.forgetNumbersOfLostFiles(inWorkOf: file) { [weak self, weak controller] in
            self?.isAskingServer = false
            guard let self, let controller, let file = controller.files.first else { return }
            // The app can have another account open since the question, and that one can have files for the same assignment.
            guard uploadManager.isOfOpenAccount(file) else { return sayNotPossibleNow(on: controller) }
            uploadManager.retry(batchID: batchID, to: uploadContext(for: assignment))
        }
    }

    /// The nightly download works for another account at the moment, or the server does not answer.
    private func sayNotPossibleNow(on page: UIViewController) {
        page.snackBarOnScreen().showSnack(
            String(localized: "This is not possible right now. Try again in a while.", bundle: .student),
            swallowDuplicatedSnacks: true
        )
    }

    func submitMediaRecording(_ controller: FilePickerViewController) {
        guard let file = controller.files.first, let url = file.localFileURL, let uti = UTI(extension: url.pathExtension) else { return }
        let mediaSource = controller.pickerSource(for: url)
        let mediaType: MediaCommentType = uti.isAudio ? .audio : .video
        let objectID = file.objectID
        // The recording gets no task in its record. No page would show it later, but each logout would ask about it. So it does not wait
        // on the phone: the person tries again at once, or the next start of the app takes it away.
        env.router.dismiss(controller) { [weak self] in
            self?.submitMediaType(mediaType, source: mediaSource, url: url, handedIn: { [weak self] in
                guard let self else { return }
                guard let file = try? uploadManager.viewContext.existingObject(with: objectID) as? File else { return }
                uploadManager.cancel(file: file)
            })
        }
    }

    func cancel(_ controller: FilePickerViewController) {
        let file = controller.files.first
        env.router.dismiss(controller) {
            // Without a file on the page, there is nothing to delete. The open account can be another one, with files for the same task.
            if let file { self.uploadManager.cancel(workOf: file) }
        }
    }

    func retry(_ controller: FilePickerViewController) {
        guard !isAskingServer else { return }
        guard let file = controller.files.first, uploadManager.isOfOpenAccount(file) else { return submit(controller) }
        isAskingServer = true
        uploadManager.askServer(aboutHandInOf: file) { [weak self, weak controller] answer in
            self?.isAskingServer = false
            guard let self, let controller else { return }
            switch answer {
            case .hasArrived: env.router.dismiss(controller)
            case .isMissing: submitAgain(controller, file: file)
            case .noAnswer: sayNotPossibleNow(on: controller)
            }
        }
    }

    func canSubmit(_ controller: FilePickerViewController) -> Bool {
        return controller.files.isEmpty == false
    }

    private var uploadManager: UploadManager {
        return env.uploadManager
    }
}

// MARK: - media_recording

extension SubmissionButtonPresenter {

    /// - parameters:
    ///   - handedIn: Called when the server has the recording.
    func submitMediaType(_ type: MediaCommentType, source: FilePickerSource?, url: URL, handedIn: @escaping () -> Void = {}) {
        guard let assignment = assignment, let userID = assignment.submission?.userID else { return }
        let env = self.env
        SchoolTelemetry.handInStarted(.recording)
        let mediaUploader = UploadMedia(type: type, url: url)
        let uploading = SubmissionButtonAlertView.uploadingAlert(mediaUploader)
        let reportError = { [weak self] (error: Error) in
            let failure = UIAlertController(title: String(localized: "Submission Failed", bundle: .student), message: error.textForPerson, preferredStyle: .alert)
            failure.addAction(UIAlertAction(title: String(localized: "Retry", bundle: .student), style: .default) { _ in
                self?.submitMediaType(type, source: source, url: url, handedIn: handedIn)
            })
            failure.addAction(UIAlertAction(title: String(localized: "Cancel", bundle: .student), style: .cancel))
            self?.show(failure)
        }
        let reportSuccess = { [weak self] in
            let success = UIAlertController(title: String(localized: "Successfully submitted!", bundle: .student), message: nil, preferredStyle: .alert)
            self?.show(success) {
                DispatchQueue.main.asyncAfter(deadline: DispatchTime.now() + .seconds(1)) {
                    env.router.dismiss(success)
                }
            }
        }
        let doneUploading = { [weak self] (error: Error?) in
            performUIUpdate { self?.env.router.dismiss(uploading) {
                if let error = error { return reportError(error) }
                handedIn()
                reportSuccess()
            } }
        }
        let createSubmission = { [weak self] (media: MediaEntry?, error: Error?) in
            if let error {
                SchoolTelemetry.handInFailed(.recording, step: .mediaService, error: error)
                return doneUploading(error)
            }
            CreateSubmission(
                context: .course(assignment.courseID),
                assignmentID: assignment.id,
                userID: userID,
                submissionType: .media_recording,
                mediaCommentID: media?.mediaID,
                mediaCommentType: type,
                mediaCommentSource: source
            )
            .settingRetrialState(self?.mediaSubmissionState)
            .fetch(environment: env) { _, _, error in doneUploading(error) }
        }
        let upload = { mediaUploader.fetch(createSubmission) }
        show(uploading, completion: upload)
    }
}

extension SubmissionButtonPresenter {
    @objc func handleCelebrate(_ notification: Notification) {
        if flags.first(where: { $0.name == "disable_celebrations" })?.enabled != true,
            notification.userInfo?["assignmentID"] as? String == assignmentID {
            performUIUpdate { self.showConfetti() }
        }
    }

    func showConfetti() {
        let viewController = (view as? UIViewController)
        let hostViewWindow = viewController?.view.window
        let modallyPresentedViewWindow = viewController?.presentedViewController?.view.window

        guard let view = hostViewWindow ?? modallyPresentedViewWindow else { return }
        let animation = LottieAnimationView(name: "confetti", bundle: .core)
        view.addSubview(animation)
        animation.pin(inside: view)
        animation.contentMode = .scaleAspectFill
        animation.play { _ in
            animation.removeFromSuperview()
        }
    }
}

// MARK: - Assignment's Helper

private extension Assignment {

    /// This represent order no. of the next attempt currently is being submitted.
    /// Use this with tracked analytics events of submission phases.
    var upcomingAttempt: Int {
        (submission?.attempt ?? 0) + 1
    }
}
