//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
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
import UIKit
import MobileCoreServices
import VisionKit
import PDFKit
import UniformTypeIdentifiers
import PhotosUI
import QuickLook

public enum FilePickerSource: CaseIterable, Comparable {
    case audio, camera, library, files, documentScan

    static var defaults: [FilePickerSource] = [.camera, .library, .files, .documentScan]

    var image: UIImage? {
        switch self {
        case .audio: .addAudioLine
        case .camera: .addCameraLine
        case .library: .addImageLine
        case .files: .addDocumentLine
        case .documentScan: UIImage(systemName: "doc.text.viewfinder")?.imageWithoutBaseline()
        }
    }

    var title: String {
        switch self {
        case .audio: String(localized: "Audio", bundle: .core)
        case .camera: String(localized: "Camera", bundle: .core)
        case .library: String(localized: "Library", bundle: .core)
        case .files: String(localized: "Files", bundle: .core)
        case .documentScan: String(localized: "Scanner", bundle: .core)
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .audio: "FilePicker.audioButton"
        case .camera: "FilePicker.cameraButton"
        case .library: "FilePicker.libraryButton"
        case .files: "FilePicker.filesButton"
        case .documentScan: "FilePicker.scannerButton"
        }
    }
}

public protocol FilePickerControllerDelegate: AnyObject {
    func cancel(_ controller: FilePickerViewController)
    func submit(_ controller: FilePickerViewController)
    func retry(_ controller: FilePickerViewController)
    func canSubmit(_ controller: FilePickerViewController) -> Bool
}

open class FilePickerViewController: UIViewController, ErrorViewController {
    @IBOutlet weak var emptyView: EmptyView!
    @IBOutlet weak var tableView: UITableView!
    @IBOutlet weak var contentView: UIView!
    @IBOutlet weak var progressView: FilePickerProgressView!

    public var submitButtonTitle = String(localized: "Submit", bundle: .core)
    /// The cancel button that shows while the files are being uploaded
    public var cancelButtonTitle = String(localized: "Cancel", bundle: .core)

    private var env: AppEnvironment = .defaultValue
    /// The person who has opened the page
    private var owner: LoginSession?
    public weak var delegate: FilePickerControllerDelegate?
    public var sources = FilePickerSource.defaults {
        didSet {
            // The kinds can change while the page is open, see `askForKindsOfFiles`.
            if areSourcesShown, sources != oldValue { showSources() }
        }
    }
    public var utis: [UTI] = [.any]
    public var mediaTypes: [String] = [UTType.movie.identifier, UTType.image.identifier]
    public var batchID = ""
    public var maxFileCount = Int.max
    /// The name that a recording gets as a file.
    public var recordingName: String?
    /// Opens the recorder at once, for an assignment that only takes sound.
    public var startsWithRecorder = false

    /// Asked again each time, as the assignment can change while the page is open.
    public var nextAttempt: () -> NextAttempt = { .free }
    /// The endings that the assignment takes, for the text of a file that it refuses. Asked again each time for the same reason.
    public var allowedExtensions: () -> [String] = { [] }
    /// A file that the assignment does not take is marked before it goes out. False for a recording, which has its own kind.
    public var checksKindOfFiles = false
    /// Asks the server for the kinds, and then calls the function that it gets. A teacher can add a kind while the page is open.
    public var askForKindsOfFiles: ((@escaping () -> Void) -> Void)?
    private var hasAskedForWrongKind = false
    private var isAskingForKinds = false
    private var lastQuestionForKinds: Date?
    private var phoneKinds: PhoneFileKinds { PhoneFileKinds(allowedExtensions: checksKindOfFiles ? allowedExtensions() : []) }
    private var photoExtension: String { phoneKinds.photoExtension ?? "jpg" }
    private var hasWrongKindOfFile: Bool { files.contains { wrongKindText(of: $0) != nil } }
    /// After the only wrong file is deleted, the page stays open for another one. False for an assignment that opens the recorder.
    public var canChooseOtherFile = false
    /// Files of a failed hand-in are on the page, and the phone can have the only copy. So "Cancel" asks first. A file that was only chosen
    /// has no context and no number yet. The files know it and not the page, because the person can close the page and open it again.
    private var hasFilesOfFailedWork: Bool { files.contains { $0.context != nil || $0.isUploaded } }
    private var hasMissingFiles: Bool { files.contains { $0.missingFiles != nil } }

    private enum Progress {
        case uploading
        /// The server has all files and gets the hand-in now. It arrives, so there is nothing to cancel any more.
        case handingIn
    }
    /// The buttons that are on the page. Nil if nothing is on its way.
    private var shownProgress: Progress?
    private var areSourcesShown = false

    private var avPermissionViewModel: AVPermissionViewModel = .init()

    private var subscriptions = Set<AnyCancellable>()
    private var pickedFilesSourceMap: [URL: FilePickerSource] = [:]
    /// The file that is open to look at or to play
    private var openedFile: URL?

    public lazy var files: UploadManager.Store = subscribeToFiles()

    private func subscribeToFiles() -> UploadManager.Store {
        let handler: UploadManager.Store.EventHandler = { [weak self] in self?.update() }
        guard let owner else { return env.uploadManager.subscribe(batchID: batchID, eventHandler: handler) }
        return env.uploadManager.subscribe(batchID: batchID, of: owner, eventHandler: handler)
    }

    public static func create(
        env: AppEnvironment,
        batchID: String = UUID.string,
        avPermissionInteractor: AVPermissionInteractor = AVPermissionInteractorLive()
    ) -> FilePickerViewController {
        let controller = loadFromStoryboard()
        controller.env = env
        controller.owner = env.sessionOnScreen
        controller.batchID = batchID
        controller.avPermissionViewModel = AVPermissionViewModel(interactor: avPermissionInteractor, env: env)
        return controller
    }

    public func pickerSource(for localFileURL: URL) -> FilePickerSource? {
        return pickedFilesSourceMap[localFileURL]
    }

    open override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundLightest
        tableView.tableFooterView = UIView(frame: .zero)
        tableView.estimatedSectionHeaderHeight = 50
        emptyView.titleText = String(localized: "Choose a File", bundle: .core)
        emptyView.bodyText = String(localized: "Attach files to your submission by tapping an option below.", bundle: .core)
        navigationController?.setToolbarHidden(false, animated: true)
        navigationController?.toolbar.tintColor = Brand.shared.linkColor

        showSources()

        update()
        files.refresh()

        NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                // Below an open picker the page is not in front. It asks when the picker closes.
                guard let self, presentedViewController == nil else { return }
                askForKinds()
            }
            .store(in: &subscriptions)
    }

    private func showSources() {
        areSourcesShown = true
        let items = {
            let sortedSources = sources.sorted()

            return sortedSources.flatMap { source in
                let item = UIBarButtonItemWithCompletion(
                    title: source.title,
                    image: source.image,
                ) { [weak self] in
                    self?.select(source: source)
                }
                item.accessibilityIdentifier = source.accessibilityIdentifier

                // flexible spaces are neccessary on iOS 18 but on iOS 26 they create separate containers instead of one, so we only add them on iOS 18
                if #available(iOS 26, *) {
                    return [item]
                } else {
                    return source == sortedSources.last ? [item] : [item, .flexibleSpace()]
                }
            }
        }()

        setToolbarItems(items, animated: true)
    }

    open override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.navigationBar.useModalStyle()
    }

    open override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Also after the camera and the scanner, which cover the whole page. The other pickers are sheets, and the page does not appear again.
        askForKinds()
        // Only once: this screen appears again after the recorder. It then shows the progress, or the retry button after a failed upload.
        guard startsWithRecorder else { return }
        startsWithRecorder = false
        if files.isEmpty { select(source: .audio) }
    }

    func update() {
        emptyView.isHidden = files.isEmpty == false
        updateProgressBar()
        updateBarButtons()
        tableView.reloadData()
        if !hasAskedForWrongKind, hasWrongKindOfFile { hasAskedForWrongKind = askForKinds() }
    }

    /// The system greys the files that do not fit, so nobody can choose one of a kind that the teacher has just added. So the page asks each
    /// time it comes to the front, and says nothing about it. Without an answer all stays as it is.
    /// - returns: False if it does not ask now.
    @discardableResult
    private func askForKinds() -> Bool {
        guard checksKindOfFiles, !isAskingForKinds, shownProgress == nil, let askForKindsOfFiles else { return false }
        // The question would go out with the login of the other account.
        guard !AppEnvironment.shared.isBusyForAnotherAccount else { return false }
        let now = Clock.now
        if let lastQuestionForKinds, now.timeIntervalSince(lastQuestionForKinds) < 30 { return false }
        lastQuestionForKinds = now
        isAskingForKinds = true
        askForKindsOfFiles { [weak self] in
            self?.isAskingForKinds = false
            self?.update()
        }
        return true
    }

    func updateProgressBar() {
        let total: Int = files.reduce(0, { $0 + $1.size })
        let sent: Int = files.reduce(0, { $0 + $1.bytesSent })
        let failed: Bool = files.first { $0.uploadError != nil } != nil
        // A file can have come to the server in an earlier try, and now it only waits.
        guard total > 0 && sent > 0 && !failed && files.containsUploading else {
            hideProgressBar()
            return
        }
        showProgressBar()
        let progress: Float = Float(sent) / Float(total)
        let format: String = String(localized: "Uploading %@ of %@", bundle: .core)
        progressView.text = String.localizedStringWithFormat(format, sent.humanReadableFileSize, total.humanReadableFileSize)
        progressView.progress = progress
    }

    func updateBarButtons() {
        let inProgress = files.first { $0.isUploading } != nil
        let failed = files.first { $0.uploadError != nil } != nil

        if inProgress {
            // upload calls this method periodically and constantly updating the button causes tap events to get dropped
            let progress: Progress = files.allSatisfy { $0.isUploaded } ? .handingIn : .uploading
            guard shownProgress != progress else { return }
            shownProgress = progress
            areSourcesShown = false
            navigationItem.leftBarButtonItems = []
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: String(localized: "Dismiss", bundle: .core), style: .plain, target: self, action: #selector(close))
            navigationItem.rightBarButtonItem?.accessibilityIdentifier = "FilePicker.closeButton"
            var toolbarItems = [makeProgressItem(), UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)]
            if progress == .handingIn {
                toolbarItems.insert(UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), at: 0)
            } else {
                // Without a network, the system waits a long time with the upload of a file. So there must be a way out.
                let cancelButton = UIBarButtonItem(title: cancelButtonTitle, style: .plain, target: self, action: #selector(stopClicked))
                cancelButton.accessibilityIdentifier = "FilePicker.cancelButton"
                toolbarItems.append(cancelButton)
            }

            setToolbarItems(toolbarItems, animated: true)
        } else if failed {
            shownProgress = nil
            areSourcesShown = false
            navigationItem.leftBarButtonItems = []
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: String(localized: "Done", bundle: .core), style: .plain, target: self, action: #selector(close))
            navigationItem.rightBarButtonItem?.accessibilityIdentifier = "FilePicker.closeButton"
            // It takes the files off the phone, and they are perhaps the only copy.
            var toolbarItems = [makeDeleteItem(), UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)]

            let reason = files.compactMap { KeptReason(uploadError: $0.uploadError) }.first
            if hasMissingFiles {
                if nextAttempt() != .notPossible { toolbarItems.append(makeRetryItem(title: submitAllAgainTitle)) }
            } else if files.allSatisfy(\.canBeSentAgain), !hasWrongKindOfFile {
                let title = reason == .newerSubmission
                    ? String(localized: "Submit anyway", bundle: .core)
                    : String(localized: "Retry", bundle: .core)
                toolbarItems.append(makeRetryItem(title: title))
            }

            setToolbarItems(toolbarItems, animated: true)
        } else {
            // The failed files are gone, so the buttons for them go too. After an upload the page closes, and nothing must change before.
            if !areSourcesShown, shownProgress == nil { showSources() }
            shownProgress = nil
            let cancel = hasFilesOfFailedWork ? #selector(deleteClicked) : #selector(cancelClicked)
            navigationItem.leftBarButtonItem = UIBarButtonItem(title: String(localized: "Cancel", bundle: .core), style: .plain, target: self, action: cancel)
            navigationItem.leftBarButtonItem?.accessibilityIdentifier = "FilePicker.cancelButton"
            let submitButton = UIBarButtonItem(title: submitButtonTitle, style: .done, target: self, action: #selector(submit))
            submitButton.isEnabled = delegate?.canSubmit(self) == true && !hasWrongKindOfFile
            submitButton.accessibilityIdentifier = "FilePicker.submitButton"
            navigationItem.rightBarButtonItem = submitButton
        }
    }

    /// The main button, in the colour of the button that hands in.
    private func makeRetryItem(title: String) -> UIBarButtonItem {
        var configuration = UIButton.Configuration.filled()
        configuration.baseBackgroundColor = Brand.shared.buttonPrimaryBackground
        configuration.baseForegroundColor = Brand.shared.buttonPrimaryText
        return makeButtonItem(title: title, identifier: "FilePicker.retryButton", configuration: configuration) { [weak self] in
            self?.retry()
        }
    }

    private func makeDeleteItem() -> UIBarButtonItem {
        var configuration = UIButton.Configuration.plain()
        if #available(iOS 26, *) { configuration = .glass() }
        configuration.baseForegroundColor = .textDanger
        let title = String(localized: "Delete", bundle: .core)
        return makeButtonItem(title: title, identifier: "FilePicker.cancelButton", configuration: configuration) { [weak self] in
            self?.deleteClicked()
        }
    }

    /// The two buttons stand beside each other. The system makes its own ones higher than a button inside an item, so both are made here.
    private func makeButtonItem(
        title: String,
        identifier: String,
        configuration: UIButton.Configuration,
        action: @escaping () -> Void
    ) -> UIBarButtonItem {
        var configuration = configuration
        configuration.title = title
        configuration.cornerStyle = .capsule
        // With the line of the text this is a little more than 44 points. The toolbar does not keep a minimum height of its buttons.
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 13, leading: 16, bottom: 13, trailing: 16)
        // With the largest text sizes, two buttons are wider than the phone. So the text stops growing, and a long press shows it large, as
        // with the buttons of the system.
        let maximumFontSize: CGFloat = 19
        configuration.titleTextAttributesTransformer = .init { attributes in
            let font = UIFont.scaledNamedFont(.semibold16)
            var result = attributes
            result.font = font.withSize(min(font.pointSize, maximumFontSize))
            return result
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.accessibilityIdentifier = identifier
        button.showsLargeContentViewer = true
        button.largeContentTitle = title
        button.addInteraction(UILargeContentViewerInteraction())
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        let item = UIBarButtonItem(customView: button)
        item.title = title
        if #available(iOS 26, *) { item.hidesSharedBackground = true }
        return item
    }

    private func makeProgressItem() -> UIBarButtonItem {
        let ring = CircleProgressView(frame: CGRect(x: 0, y: 0, width: 20, height: 20))
        NSLayoutConstraint.activate([
            ring.widthAnchor.constraint(equalToConstant: 20),
            ring.heightAnchor.constraint(equalToConstant: 20)
        ])
        let label = UILabel()
        label.text = String(localized: "Submitting...", bundle: .core)
        label.font = .scaledNamedFont(.medium16)
        label.textColor = .textDarkest
        let stack = UIStackView(arrangedSubviews: [ring, label])
        stack.spacing = 8
        stack.alignment = .center
        stack.isAccessibilityElement = true
        stack.accessibilityLabel = label.text
        stack.accessibilityIdentifier = "FilePicker.progressLabel"
        return UIBarButtonItem(customView: stack)
    }

    @objc
    func close() {
        dismiss(animated: true, completion: nil)
    }

    @objc
    func cancelClicked() {
        delegate?.cancel(self)
    }

    /// Deletes nothing, so it asks nothing. The page shows the work as not handed in then, with its buttons.
    @objc
    func stopClicked() {
        guard let file = files.first else { return }
        env.uploadManager.stop(workOf: file)
    }

    /// Only if the rest of the work can go out again.
    private var filesToReplace: [File] {
        guard canChooseOtherFile, !hasMissingFiles, files.allSatisfy({ $0.mustBeReplaced || $0.canBeSentAgain }) else { return [] }
        return files.filter { $0.mustBeReplaced }
    }

    @objc
    func deleteClicked() {
        let staysOpen = !filesToReplace.isEmpty
        let message = if hasMissingFiles {
            String(localized: "The files are deleted here. What is handed in stays.", bundle: .core)
        } else if filesToReplace.count == 1, files.count > 1 {
            String(localized: "Are you sure you want to remove this file?", bundle: .core)
        } else {
            String(localized: "Do you want to delete what is not handed in?", bundle: .core)
        }
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel))
        alert.addAction(AlertAction(String(localized: "Delete", bundle: .core), style: .destructive) { [weak self] _ in
            // While the question was open, the app can have started to send the work, or the server can have got it.
            guard let self, !files.isEmpty, shownProgress == nil else { return }
            guard staysOpen else { return cancelClicked() }
            env.uploadManager.deleteFilesToReplace(in: files.all)
            update()
        })
        env.router.show(alert, from: self, options: .modal())
    }

    @objc
    func submit() {
        // A page with one file hands in by itself.
        guard !hasWrongKindOfFile else { return }
        delegate?.submit(self)
    }

    private func wrongKindText(of file: File) -> String? {
        checksKindOfFiles ? file.wrongKindText(allowedExtensions: allowedExtensions()) : nil
    }

    @objc
    func retry() {
        guard hasMissingFiles else { return sendAgain() }
        switch nextAttempt() {
        case .free: sendAgain()
        case .counts: askBeforeNextAttempt()
        // The phone has heard since that this was the last attempt. The server would refuse another one.
        case .notPossible: update()
        }
    }

    private func askBeforeNextAttempt() {
        let alert = UIAlertController(
            title: nil,
            message: String(localized: "It counts as a new attempt.", bundle: .core),
            preferredStyle: .alert
        )
        alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel))
        alert.addAction(AlertAction(submitAllAgainTitle, style: .default) { [weak self] _ in
            guard let self else { return }
            if nextAttempt() == .notPossible { update() } else { sendAgain() }
        })
        env.router.show(alert, from: self, options: .modal())
    }

    private var submitAllAgainTitle: String { String(localized: "Submit all again", bundle: .core) }

    private func sendAgain() {
        delegate?.retry(self)
    }

    func showProgressBar() {
        self.view.layoutIfNeeded()
        UIView.animate(withDuration: 0.4) {
            self.progressView.isHidden = false
            self.view.layoutIfNeeded()
        }
    }

    func hideProgressBar() {
        self.view.layoutIfNeeded()
        UIView.animate(withDuration: 0.4) {
            self.progressView.isHidden = true
            self.view.layoutIfNeeded()
        }
    }

    func didReachMaxFileCount() {
        submit()
    }

    func select(source: FilePickerSource) {
        switch source {
        case .camera:
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return }
            avPermissionViewModel.performAfterVideoPermissions(from: .init(self)) { [weak self] in
                guard let self else { return }

                let cameraController = UIImagePickerController()
                cameraController.delegate = self
                cameraController.sourceType = .camera
                // One of the two can be gone since the page showed the button. Without any type, the camera stops the app.
                let types = phoneKinds.cameraTypes
                cameraController.mediaTypes = checksKindOfFiles && !types.isEmpty ? types : mediaTypes
                self.env.router.show(cameraController, from: self, options: .modal())
            }
        case .library:
            let libraryController = PHPickerViewController(configuration: createPHPickerViewConfig())
            libraryController.delegate = self
            // A swipe down closes it without a word to its own delegate.
            libraryController.presentationController?.delegate = self
            env.router.show(libraryController, from: self, options: .modal())
        case .files:
            let documentTypes = utis.compactMap { $0.uttype }
            let documentPicker = UIDocumentPickerViewController(forOpeningContentTypes: documentTypes, asCopy: true)
            documentPicker.delegate = self
            env.router.show(documentPicker, from: self, options: .modal())
        case .audio:
            avPermissionViewModel.performAfterMicrophonePermission(from: .init(self)) { [weak self] in
                guard let self else { return }

                let audioRecorder = AudioRecorderViewController.create()
                audioRecorder.delegate = self
                audioRecorder.view.backgroundColor = .backgroundLightest
                audioRecorder.modalPresentationStyle = .formSheet
                // A swipe down must not throw the recording away.
                self.env.router.show(audioRecorder, from: self, options: .modal(isDismissable: false))
            }
        case .documentScan:
            #if !targetEnvironment(simulator)
            if VNDocumentCameraViewController.isSupported {
                let scanner = VNDocumentCameraViewController()
                scanner.delegate = self
                env.router.show(scanner, from: self, options: .modal())
            }
            #endif
        }
    }
}

extension FilePickerViewController: KeepsUnsentWork {
    /// Nothing is lost before a file is chosen, so a recording on top of this page can have its own warning.
    var keepsUnsentWork: Bool { files.isEmpty }
}

extension FilePickerViewController: AudioRecorderDelegate {
    public func cancel(_ controller: AudioRecorderViewController) {
        controller.dismiss(animated: true) { [weak self] in self?.askForKinds() }
    }

    public func send(_ controller: AudioRecorderViewController, url: URL) {
        controller.dismiss(animated: true, completion: { [weak self] in
            guard let self else { return }
            let file = recordingName.map { RecordingFile.rename(url, to: $0) } ?? url
            add(file, source: .audio)
            askForKinds()
        })
    }
}

extension FilePickerViewController: UIDocumentPickerDelegate {
    func add(_ url: URL, source: FilePickerSource) {
        env.uploadManager.viewContext.performAndWait {

            do {
                let file = try env.uploadManager.add(url: url, batchID: self.batchID, of: owner)
                if let localURL = file.localFileURL {
                    pickedFilesSourceMap[localURL] = source
                }
                UIAccessibility.announcePersistently(String(localized: "File added", bundle: .core))
                    .sink { [weak self] _ in
                        guard let self else { return }
                        if self.files.count == self.maxFileCount { self.didReachMaxFileCount() }
                    }
                    .store(in: &self.subscriptions)
            } catch {
                self.showError(error)
            }
        }
    }

    public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        for url in urls { add(url, source: .files) }
        askForKinds()
    }

    public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        askForKinds()
    }
}

extension FilePickerViewController: UIAdaptivePresentationControllerDelegate {
    public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        askForKinds()
    }
}

extension FilePickerViewController: PHPickerViewControllerDelegate {
    public func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        askForKinds()
        for result in results {
            let itemProvider = result.itemProvider
            if itemProvider.canLoadObject(ofClass: UIImage.self) {
                handlePickedImage(itemProvider)
            } else if itemProvider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                handlePickedVideo(itemProvider)
            }
        }
    }

    private func handlePickedImage(_ provider: NSItemProvider) {
        provider.loadObject(ofClass: UIImage.self) { [weak self] image, error in
            guard let self else { return }
            if let error {
                DispatchQueue.main.async {
                    self.showError(error)
                }
                return
            }
            if let image = image as? UIImage {
                DispatchQueue.main.async {
                    do {
                        self.add(try PickedMedia.save(image.normalize(), pathExtension: self.photoExtension), source: .library)
                    } catch {
                        self.showError(error)
                    }
                }
            }
        }
    }

    private func handlePickedVideo(_ provider: NSItemProvider) {
        provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { [weak self] url, error in
            guard let self else { return }

            if let error {
                DispatchQueue.main.async { self.showError(error) }
                return
            }

            guard let url else {
                DispatchQueue.main.async {
                    self.showError(message: String(localized: "Could not load video from library.", bundle: .core))
                }
                return
            }

            do {
                let film = try PickedMedia.save(filmAt: url)
                DispatchQueue.main.async {
                    self.add(film, source: .library)
                }
            } catch {
                DispatchQueue.main.async {
                    self.showError(error)
                }
            }
        }
    }

    private func createPHPickerViewConfig() -> PHPickerConfiguration {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.selectionLimit = maxFileCount
        config.selection = .ordered
        let types = checksKindOfFiles ? phoneKinds.libraryTypes : mediaTypes
        var filters: [PHPickerFilter] = []
        if types.contains(UTType.image.identifier) { filters.append(.images) }
        if types.contains(UTType.movie.identifier) { filters.append(.videos) }
        config.filter = .any(of: filters.isEmpty ? [.images, .videos] : filters)
        return config
    }
}

extension FilePickerViewController: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    public func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        let source: FilePickerSource = picker.sourceType == .camera ? .camera : .library
        do {
            if let image = info[.editedImage] as? UIImage ?? info[.originalImage] as? UIImage {
                add(try PickedMedia.save(image.normalize(), pathExtension: photoExtension), source: source)
            } else if let videoURL = info[.mediaURL] as? URL {
                add(try PickedMedia.save(filmAt: videoURL), source: source)
            }
        } catch {
            showError(error)
        }
    }
}

extension FilePickerViewController: UITableViewDelegate, UITableViewDataSource {
    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return files.count
    }

    private var failedHandIn: FailedHandIn? { FailedHandIn(files: files.all, allowedExtensions: allowedExtensions()) }

    public func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        failedHandIn?.headline == nil ? 0 : UITableView.automaticDimension
    }

    /// The fault of the whole work stands one time above the files.
    public func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard let headline = failedHandIn?.headline else { return nil }
        let header = UITableViewHeaderFooterView()
        var content = UIListContentConfiguration.plainHeader()
        content.text = headline
        content.textProperties.font = .scaledNamedFont(.semibold14)
        content.textProperties.color = .textDanger
        content.textProperties.transform = .none
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        header.contentConfiguration = content
        header.backgroundConfiguration = .clear()
        header.backgroundConfiguration?.backgroundColor = .backgroundLightest
        header.accessibilityIdentifier = "FilePicker.headline"
        return header
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell: FilePickerCell = tableView.dequeue(for: indexPath)
        cell.backgroundColor = .backgroundLightest
        cell.filesOfWork = files.all
        cell.allowedExtensions = allowedExtensions()
        cell.failedHandIn = failedHandIn
        cell.wrongKindText = files[indexPath.row].flatMap { wrongKindText(of: $0) }
        cell.file = files[indexPath.row]
        if hasMissingFiles, nextAttempt() == .notPossible {
            cell.subtitleLabel.text = [cell.subtitleLabel.text, MissingFiles.writeToTeacher].compactMap { $0 }.joined(separator: " ")
        }
        // The button below deletes the only file of a failed work.
        if files.count == 1, files.containsError { cell.removeButton.isHidden = true }
        cell.accessibilityIdentifier = "FilePickerListItem.\(indexPath.row)"
        cell.delegate = self
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        // The row says already what went wrong.
        guard let url = files[indexPath.row]?.localFileURL, FileManager.default.fileExists(atPath: url.path) else { return }
        open(url)
    }

    /// Shows a document or a picture, and plays a recording.
    private func open(_ url: URL) {
        openedFile = url
        let controller = QLPreviewController()
        controller.dataSource = self
        env.router.show(controller, from: self, options: .modal())
    }
}

extension FilePickerViewController: QLPreviewControllerDataSource {

    public func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
        openedFile == nil ? 0 : 1
    }

    public func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        (openedFile ?? URL(fileURLWithPath: "")) as NSURL
    }
}

extension FilePickerViewController: VNDocumentCameraViewControllerDelegate {

    var shouldMergeScannedImagesIntoPDF: Bool { phoneKinds.scan == .pdf }

    private func proposeFilenameForNewPDFScan() -> String {
        // This gives a reasonably consistent unique ID
        // necessary to avoid name conflicts across upload batches
        let prefix = batchID
            .split(separator: "-")
            .compactMap({ $0.prefix(2) })
            .map(String.init)
            .joined()
        let scannedCount = pickedFilesSourceMap.filter({ $0.value == .documentScan }).count
        return "Scan_b\(prefix)_\(scannedCount + 1).pdf"
    }

    public func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
        controller.dismiss(animated: true)

        if shouldMergeScannedImagesIntoPDF {
            let pdfDocument = PDFDocument()
            let pages = (0 ..< scan.pageCount).compactMap { index -> PDFPage? in
                let image = scan.imageOfPage(at: index)

                let mediaBoxSize = image.size.downscaledToFit(.letterSize)
                if mediaBoxSize.isZero { return nil }

                return PDFPage(
                    image: image,
                    options: [
                        .compressionQuality: 0.8,
                        .mediaBox: CGRect(origin: .zero, size: mediaBoxSize)
                    ]
                )
            }

            pages.forEach {
                pdfDocument.insert($0, at: pdfDocument.pageCount)
            }

            do {
                let proposeName = proposeFilenameForNewPDFScan()
                add(try pdfDocument.write(name: proposeName), source: .documentScan)
            } catch {
                showError(error)
            }
        } else {
            for i in 0 ..< scan.pageCount {
                do {
                    let image = scan.imageOfPage(at: i)
                    add(try PickedMedia.save(image, pathExtension: photoExtension), source: .documentScan)
                } catch {
                    showError(error)
                }
            }
        }
    }
}

extension FilePickerViewController: FilePickerCellDelegate {
    func removeFile(_ file: File) {
        let title = String(localized: "Remove File", bundle: .core)
        let message = String(localized: "Are you sure you want to remove this file?", bundle: .core)
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel))
        alert.addAction(AlertAction(String(localized: "Remove", bundle: .core), style: .default, handler: { [weak self] _ in
            guard let self else { return }
            // While the question was open, the app can have started to send the work.
            guard canChooseOtherFile, files.containsError, !hasMissingFiles, !files.containsUploading else {
                return env.uploadManager.cancel(file: file)
            }
            env.uploadManager.delete(file, fromFailedHandIn: files.all)
        }))
        env.router.show(alert, from: self, options: .modal())
    }
}

// MARK: - Page Size Utils

private extension CGSize {

    static let fittingDPI: CGFloat = 1.5 * 72

    /// Letter size for (1.5 * 72) dpi resolution. 72 DPI is the standard for digital screen
    /// and web images. While (1.5 * 72) dpi is definitely suitable for screens, it can
    /// also provide good print quality for submissions as well, and it also produces a fairly
    /// zoomable document when viewed on Canvas Web DocViewer.
    static var letterSize: CGSize {
        CGSize(width: 8.5 * fittingDPI, height: 11 * fittingDPI)
    }
}

extension FilePickerViewController: HandInFaultPage {

    public func showsFault(ofHandInTo assignmentID: String) -> Bool {
        batchID == "assignment-\(assignmentID)" && files.contains { $0.uploadError != nil }
    }
}
