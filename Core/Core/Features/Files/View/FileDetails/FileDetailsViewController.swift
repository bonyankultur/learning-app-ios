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

import AVKit
import Combine
import CombineSchedulers
import QuickLook
import QuickLookThumbnailing
import UIKit
import WebKit

public class FileDetailsViewController: ScreenViewTrackableViewController, CoreWebViewLinkDelegate, ErrorViewController {
    @IBOutlet weak var spinnerView: CircleProgressView!
    @IBOutlet weak var arButton: UIButton!
    @IBOutlet weak var arImageView: UIImageView!
    @IBOutlet weak var contentView: UIView!
    @IBOutlet weak var copiedLabel: UILabel!
    @IBOutlet weak var copiedView: UIView!
    @IBOutlet weak var lockLabel: UILabel!
    @IBOutlet weak var lockView: UIView!
    @IBOutlet weak var progressView: UIProgressView!
    @IBOutlet weak var toolbar: UIToolbar!
    @IBOutlet weak var toolbarLinkButton: UIBarButtonItem!
    @IBOutlet weak var toolbarShareButton: UIBarButtonItem!
    @IBOutlet weak var viewModulesButton: UIButton!

    lazy var editButton = UIBarButtonItem(title: String(localized: "Edit", bundle: .core), style: .plain, target: self, action: #selector(edit))
    lazy var shareButton = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(share(_:)))

    var assignmentID: String?
    var context: Context?
    var downloadTask: APITask?
    var env: AppEnvironment = .shared
    public var fileID: String = ""
    var loadObservation: NSKeyValueObservation?
    var remoteURL: URL?
    var localURL: URL?
    var originURL: URLComponents?
    var canEdit: Bool = true
    private var mayEditOwnFile = false
    private var studentFile: StudentFile?
    private var filmTurn: FilmTurn?
    public var userInfoOfLinks: [String: Any]? { studentFile == nil ? nil : StudentFile.userInfoOfLinks }

    private var fileRoute: String {
        "\(context?.pathComponent ?? "")/files/\(fileID)"
    }

    public lazy var screenViewTrackingParameters = ScreenViewTrackingParameters(
        eventName: fileRoute
    )
    lazy var files = env.subscribe(GetFile(context: context, fileID: fileID)) { [weak self] in
        self?.update()
    }
    public var offlineFileSource: OfflineFileSource?
    private var accessReportInteractor: FileAccessReportInteractor?
    private var studentAccessInteractor: StudentAccessInteractor?
    private var subscriptions = Set<AnyCancellable>()
    private var offlineFileInteractor: OfflineFileInteractor?
    private var scheduler: AnySchedulerOf<DispatchQueue>!
    private var imageLoader: ImageLoader?
    private weak var officeView: UIView?
    private var isFileLocalURLAvailable: Bool { localURL != nil }
    private var isPresentingOfflineModeAlert = false
    public var didFinishLoading: () -> Void = { }

    public static func create(
        context: Context?,
        fileID: String,
        originURL: URLComponents? = nil,
        assignmentID: String? = nil,
        canEdit: Bool = true,
        studentFile: StudentFile? = nil,
        offlineFileInteractor: OfflineFileInteractor = OfflineFileInteractorLive(),
        studentAccessInteractor: StudentAccessInteractor? = nil,
        environment: AppEnvironment,
        scheduler: AnySchedulerOf<DispatchQueue> = .main
    ) -> FileDetailsViewController {
        let controller = loadFromStoryboard()
        controller.assignmentID = assignmentID
        controller.context = context
        controller.fileID = fileID
        controller.originURL = originURL
        controller.env = environment
        controller.offlineFileInteractor = offlineFileInteractor
        controller.studentAccessInteractor = studentAccessInteractor
        // The bar at the bottom comes with the right to edit, and it has the link and a share button without a question.
        controller.mayEditOwnFile = canEdit && controller.env.app == .teacher
        controller.canEdit = controller.mayEditOwnFile && studentFile == nil
        controller.studentFile = studentFile
        controller.scheduler = scheduler

        if let context {
            controller.accessReportInteractor = FileAccessReportInteractor(context: context,
                                                                           fileID: fileID,
                                                                           api: controller.env.api)
        }

        return controller
    }

    public static func create(
        context: Context?,
        fileID: String,
        offlineFileSource: OfflineFileSource,
        offlineFileInteractor: OfflineFileInteractor = OfflineFileInteractorLive(),
        environment: AppEnvironment
    ) -> FileDetailsViewController {
        let controller = loadFromStoryboard()
        controller.context = context
        controller.fileID = fileID
        controller.env = environment
        controller.offlineFileSource = offlineFileSource
        controller.offlineFileInteractor = offlineFileInteractor

        if let context {
            controller.accessReportInteractor = FileAccessReportInteractor(context: context,
                                                                           fileID: fileID,
                                                                           api: controller.env.api)
        }

        return controller
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        SchoolTelemetry.cover(view)
        view.backgroundColor = .backgroundLightest
        // Not the colour of the page that opens the file: a message opens it in a sheet, and there the buttons had the blue of iOS.
        view.tintColor = Brand.shared.primary
        contentView.backgroundColor = .backgroundLightest

        if env.app == .horizon {
            spinnerView.isHidden = true
        }

        arButton.setTitle(String(localized: "Augment Reality", bundle: .core), for: .normal)
        arButton.isHidden = true
        arImageView.isHidden = true

        copiedLabel.text = String(localized: "Copied!", bundle: .core)

        lockView.isHidden = true

        if presentingViewController != nil,
           navigationItem.leftBarButtonItem == nil,
           navigationController?.viewControllers.count == 1 {
            addDoneButton(side: .left)
        }
        updateButtons()
        editButton.accessibilityIdentifier = "FileDetails.editButton"
        shareButton.accessibilityIdentifier = "FileDetails.shareButton"
        shareButton.isEnabled = false

        progressView.progress = 0
        progressView.progressTintColor = Brand.shared.primary

        toolbar.tintColor = Brand.shared.linkColor
        toolbarLinkButton.accessibilityIdentifier = "FileDetails.copyButton"
        toolbarLinkButton.accessibilityLabel = String(localized: "Copy Link", bundle: .core)
        toolbarShareButton.accessibilityIdentifier = "FileDetails.shareButton"

        viewModulesButton.setTitle(String(localized: "View Modules", bundle: .core), for: .normal)
        viewModulesButton.isHidden = true

        NotificationCenter.default.addObserver(self, selector: #selector(fileEdited(_:)), name: .init("file-edit"), object: nil)

        view.layoutIfNeeded()
        files.refresh()
        askForOwnerIfUnknown()

        accessReportInteractor?
            .reportFileAccess()
            .sink()
            .store(in: &subscriptions)

        studentAccessInteractor?
            .isRestricted()
            .receive(on: scheduler)
            .sink { [weak self] isRestricted in
                self?.shareButton.isHidden = isRestricted
            }
            .store(in: &subscriptions)
    }

    /// For files that the teacher can edit, "Edit" stands at the top, and the bar has the share button. The file of a message has its share
    /// button at the top, and it belongs to the person who sent it, so there is no bar for the link alone.
    private func updateButtons() {
        navigationItem.rightBarButtonItem = canEdit ? editButton : shareButton
        toolbar.isHidden = !canEdit
    }

    private func askForOwnerIfUnknown() {
        guard let studentFile, !studentFile.isOwnerKnown else { return }
        env.api.makeRequest(GetFileOwnerRequest(fileID: fileID)) { [weak self] answer, _, _ in performUIUpdate {
            // Without an answer it stays the file of a student.
            guard let self, let owner = answer?.user?.id?.value, owner == self.env.currentSession?.userID else { return }
            self.studentFile = nil
            self.canEdit = self.mayEditOwnFile
            self.updateButtons()
        } }
    }

    public func handleLink(_ url: URL) -> Bool {
        AppEnvironment.shared.router.route(to: url, userInfo: userInfoOfLinks, from: self)
        return true
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        officeView?.frame = contentView.bounds
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        env.userDefaults?.submitAssignmentCourseID = context?.contextType == .course ? context?.id : nil
        env.userDefaults?.submitAssignmentID = assignmentID
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        downloadTask?.cancel()
    }

    @objc func fileEdited(_ notification: NSNotification) {
        guard notification.userInfo?["id"] as? String == fileID else { return }
        files.refresh(force: true)
    }

    private func update() {
        // Another page can load the same file before this one is on the screen. This page reads it again when it opens.
        guard isViewLoaded else { return }
        if offlineFileInteractor?.isOffline == true {
            return handleOfflineFileLoad()
        }

        guard let file = files.first else {
            if let error = files.error {
                // If file download failed because of a forbidden error and we have a verifier token, then we modify the url and try to open the file in a webview.
                if var url = originURL, url.containsVerifier, error.isForbidden {
                    if !url.path.hasSuffix("download") {
                        url.path.append("/download")
                        url.queryItems?.append(URLQueryItem(name: "download_frd", value: "1"))
                    }
                    if let urlRaw = url.url {
                        RemoteLogger.shared.logBreadcrumb(route: "\(fileRoute)/webview")
                        embedWebView(for: urlRaw, isLocalURL: false)
                    } else {
                        showError(error)
                    }
                } else {
                    showError(error)
                }
            } else if files.requested,
                      !files.pending,
                      !files.isToBeUpdated,
                      localURL == nil {

                RemoteLogger
                    .shared
                    .logError(
                        name: "Failed to show File details view. Popping back to previous screen.",
                        reason: "Unknown state upon loading (\(fileRoute)) file information"
                    )

                // File was deleted, go back.
                env.router.dismiss(self)
            }
            return
        }

        RemoteLogger.shared.logBreadcrumb(route: fileRoute)

        updateSubtitle()
        title = file.shownName
        lockLabel.text = file.lockExplanation
        lockView.isHidden = !file.lockedForUser
        // TODO: viewModulesButton.isHidden = file.lockInfo.contextModule != nil
        if file.lockedForUser {
            doneLoading()
        } else if let file = files.first, let url = file.url, remoteURL != url {
            remoteURL = url
            downloadFile(at: url)
        }
    }

    /// A file can also be of a person or a submission. Then it has no course here.
    private func updateSubtitle() {
        guard #available(iOS 26, *), let context, context.contextType == .course else { return }
        let course: Course? = env.database.viewContext.first(where: #keyPath(Course.id), equals: context.id)
        navigationItem.subtitle = course?.nameWithClass
    }

    private func handleOfflineFileLoad() {
        if isFileLocalURLAvailable {
            // File is already loaded, nothing to do, this is just an unnecessary update() call.
            return
        }

        if isPresentingOfflineModeAlert {
            // We failed to load the offline file and the error dialog is already presented.
            // Nothing to do, this is just an unnecessary update() call.
            return
        }

        if offlineFileInteractor?.isItemAvailableOffline(source: offlineFileSource) == true {
            // File is not in CoreData but downloaded via rich content parsing
           downloadFile(at: nil)
        } else if let file = files.first, let url = file.url {
            // File is in CoreData and was downloaded as a course file in the Files course tab.
            downloadFile(at: url)
        } else {
            // This is a file that was not downloaded for offline mode.
            isPresentingOfflineModeAlert = true
            UIAlertController.showItemNotAvailableInOfflineAlert { [weak self] in
                guard let self else { return }
                env.router.dismiss(self)
            }
        }
    }

    func embedAudioView(for url: URL) {
        let player = AudioPlayerViewController.create()
        player.load(url: url)
        let container = UIView()
        contentView.addSubview(container)
        container.pin(inside: contentView, leading: 16, trailing: 16, top: nil, bottom: nil)
        // In the upper half: on the page of a submission a drawer covers the lower half.
        NSLayoutConstraint(
            item: container,
            attribute: .centerY,
            relatedBy: .equal,
            toItem: contentView,
            attribute: .centerY,
            multiplier: 0.5,
            constant: 0
        ).isActive = true
        embed(player, in: container)
        doneLoading()
    }

    func embedVideoView(for url: URL) {
        let controller = AVPlayerViewController()
        let player = AVPlayer(url: url)
        controller.player = player
        filmTurn = FilmTurn(player)
        // In a film that stands still, the system would offer to copy or share a part of the picture.
        controller.allowsVideoFrameAnalysis = studentFile == nil
        controller.view.accessibilityIdentifier = "FileDetails.videoPlayer"
        embed(controller, in: contentView)
        BackgroundVideoPlayer.shared.connect(controller)
        doneLoading()
    }

    func embedWebView(for url: URL, isLocalURL: Bool = true) {
        let features: [CoreWebViewFeature] = studentFile == nil ? [.invertColorsInDarkMode] : [.invertColorsInDarkMode, .disableShareMenu]
        let webView = CoreWebView(features: features)
        contentView.addSubview(webView)
        webView.pinWithThemeSwitchButton(inside: contentView)
        webView.linkDelegate = self
        webView.setupStudioFeatures(context: context, env: env)
        webView.accessibilityLabel = "FileDetails.webView"
        progressView.progress = 0
        setupLoadObservation(for: webView)

        if isLocalURL {
            webView.loadFileURL(url, allowingReadAccessTo: url)
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    func embedImageWrappedInWebView(for url: URL) {
        let webView = ImageWrapperUIKitWebView()
        contentView.addSubview(webView)
        webView.pin(inside: contentView)
        webView.accessibilityLabel = "FileDetails.webView"
        progressView.progress = 0
        setupLoadObservation(for: webView)

        webView.loadImageURL(url, baseURL: URL.Directories.temporary, fill: false, restrictZoom: false)
    }

    private func setupLoadObservation(for webView: WKWebView) {
        loadObservation = webView.observe(\.estimatedProgress, options: .new) { [weak self] webView, _ in
            self?.progressView.setProgress(Float(webView.estimatedProgress), animated: true)
            guard webView.estimatedProgress >= 1 else { return }
            self?.loadObservation = nil
            self?.doneLoading(in: webView)
        }
    }

    func doneLoading(in webView: WKWebView? = nil) {
        let isDownloadingAttachment = (webView as? CoreWebView).flatMap { $0.isDownloadingAttachment } ?? false

        spinnerView.isHidden = isDownloadingAttachment == false
        progressView.isHidden = true
        let courseID = context?.contextType == .course ? context?.id : nil
        NotificationCenter.default.post(moduleItem: .file(fileID), completedRequirement: .view, courseID: courseID ?? "")
        DispatchQueue.main.async { [weak self] in
            self?.didFinishLoading()
        }
    }

    @IBAction func viewModules() {
        env.router.route(to: "\(context?.pathComponent ?? "")/modules", from: self)
    }

    @objc func edit() {
        env.router.route(
            to: "\(context?.pathComponent ?? "")/files/\(fileID)/edit",
            from: self,
            options: .modal(isDismissable: false, embedInNav: true)
        )
    }

    @IBAction func share(_ sender: UIBarButtonItem) {
        guard offlineFileInteractor?.isOffline == false else { return UIAlertController.showItemNotAvailableInOfflineAlert() }
        guard let url = localURL else { return }
        guard let studentFile else { return openShareSheet(url, at: sender) }
        studentFile.askBeforeSharing(from: self, env: env) { [weak self] in self?.openShareSheet(url, at: sender) }
    }

    private func openShareSheet(_ url: URL, at sender: UIBarButtonItem) {
        let copy = files.first.flatMap { try? SharedFile(copying: url, name: $0.shownName) }
        let controller = copy?.makeShareSheet() ?? CoreActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.popoverPresentationController?.barButtonItem = sender
        env.router.show(controller, from: self, options: .modal())
    }

    @IBAction func copyLink() {
        UIPasteboard.general.url = env.api.baseURL.appendingPathComponent("files/\(fileID)/download")
        UIAccessibility.post(notification: .announcement, argument: copiedLabel.text)
        copiedView.alpha = 0
        copiedView.isHidden = false
        view.layoutIfNeeded()
        UIView.animate(withDuration: 0.2, animations: {
            self.copiedView.alpha = 1
            self.view.layoutIfNeeded()
        }, completion: { _ in
            UIView.animate(withDuration: 0.2, delay: 1, animations: {
                self.copiedView.alpha = 0
                self.view.layoutIfNeeded()
            }, completion: { _ in
                self.copiedView.isHidden = true
            })
        })
    }

    var filePathComponent: String? {
        guard
            let sessionID = env.currentSession?.uniqueID
        else {
            return nil
        }
        switch offlineFileSource {
        case .privateFile:
            return offlineFileInteractor?.filePath(
                source: offlineFileSource
            )
        default:
            guard let name = files.first?.filename else { return nil }
            if offlineFileInteractor?.isOffline == true {
                guard let contextId = context?.id, let fileName = files.first?.filename else { return nil }
                return offlineFileInteractor?.filePath(sessionID: sessionID, courseId: contextId, fileID: fileID, fileName: fileName)
            } else {
                return "\(sessionID)/\(fileID)/\(name)"
            }
        }
    }
}

// MARK: - URLSessionDownloadDelegate

extension FileDetailsViewController: URLSessionDownloadDelegate {
    func downloadFile(at url: URL?) {
        switch offlineFileSource {
        case .privateFile:
            loadOfflineFile()
        default:
            guard let url else { return }
            loadCoreDataFile(url: url)
        }
    }

    private func loadOfflineFile() {
        guard let filePathComponent = filePathComponent else { return }
        let fileURL = URL.Directories.documents.appendingPathComponent(filePathComponent)
        var mimeClass = fileURL.mimeType()
        // application/pdf --> pdf
        // image/png, image/jpeg, ... --> image
        if mimeClass.contains("application") {
            if let suffix = mimeClass.split(separator: "/").last {
                mimeClass = String(suffix)
            }
        } else {
            if let prefix = mimeClass.split(separator: "/").first {
                mimeClass = String(prefix)
            }
        }

        localURL = fileURL
        title = files.first?.shownName ?? localURL?.lastPathComponent

        if let path = localURL?.path, FileManager.default.fileExists(atPath: path) { return downloadComplete(mimeClass: mimeClass, contentType: nil) }
    }

    private func loadCoreDataFile(url: URL) {
        guard
            let filePathComponent = filePathComponent,
            files.first?.mimeClass != nil
        else {
            return
        }

        let location = offlineFileInteractor?.isOffline == true ? URL.Directories.documents : URL.Directories.temporary

        localURL = location.appendingPathComponent(filePathComponent)

        if let path = localURL?.path, FileManager.default.fileExists(atPath: path) { return downloadComplete() }
        downloadTask = API(urlSession: URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)).makeDownloadRequest(url)
        downloadTask?.resume()
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        performUIUpdate {
            self.progressView.setProgress(Float(totalBytesWritten) / Float(totalBytesExpectedToWrite), animated: true)
        }
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let localURL = localURL else { return }
        if let status = (downloadTask.response as? HTTPURLResponse)?.statusCode, status >= 400 {
            if status == 404 {
                return performUIUpdate {
                    self.showFileNoLongerExistsDialog()
                }
            } else {
                return showError(APIError.from(
                    data: try? Data(contentsOf: location),
                    response: downloadTask.response,
                    error: NSError.internalError()
                ))
            }
        }
        do {
            try FileManager.default.createDirectory(at: localURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: localURL.path) {
                try FileManager.default.removeItem(at: localURL)
            }
            try FileManager.default.moveItem(at: location, to: localURL)
        } catch {
            showError(error)
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error, (error as NSError).code != NSURLErrorCancelled { showError(error) }
        downloadTask = nil
        performUIUpdate { self.downloadComplete() }
        session.finishTasksAndInvalidate()
    }

    private func showFileNoLongerExistsDialog() {
        let alert = UIAlertController(title: String(localized: "File No Longer Exists", bundle: .core),
                                      message: String(localized: "The file has been deleted by the author.", bundle: .core),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Close", bundle: .core),
                                      style: .default,
                                      handler: { [env] _ in
            env.router.dismiss(self)
        }))
        env.router.show(alert, from: self, options: .modal())
    }

    func downloadComplete() {
        guard let file = files.first else { return }
        return downloadComplete(mimeClass: file.mimeClass, contentType: file.contentType)
    }

    func downloadComplete(mimeClass: String?, contentType: String?) {
        guard let localURL = localURL, FileManager.default.fileExists(atPath: localURL.path) else { return }
        if localURL.lastPathComponent == "download" && localURL.pathExtension == "" {
            return performUIUpdate {
                self.showFileNoLongerExistsDialog()
            }
        }
        shareButton.isEnabled = true
        switch (mimeClass, contentType) {
        case ("audio", _):
            embedAudioView(for: localURL)
        case (_, let type) where type?.hasPrefix("audio/") == true:
            embedAudioView(for: localURL)
        case ("image", _), (_, "image/heic"):
            embedImageOrWebView(for: localURL)
        case (_, "model/vnd.usdz+zip"):
            // The full page of Quick Look has a share button.
            if studentFile == nil { embedQLThumbnail() } else { embedOfficeView() }
        case ("pdf", _), (_, "application/pdf"):
            embedPDFView(for: localURL)
        case ("video", _):
            embedVideoView(for: localURL)
        case _ where Self.officeExtensions.contains(localURL.pathExtension.lowercased()):
            embedOfficeView()
        default:
            embedWebView(for: localURL)
        }
    }
}

extension FileDetailsViewController: UIScrollViewDelegate {
    private func embedImageOrWebView(for url: URL) {
        imageLoader = ImageLoader(url: url, frame: .zero, shouldFailForAnimatedGif: true) { [weak self] result in
            if result.error as? ImageLoaderError == .animatedGifFound {
                self?.embedImageWrappedInWebView(for: url)
                self?.imageLoader = nil
            } else {
                self?.embedImageView(for: url)
                self?.imageLoader = nil
            }
        }
        imageLoader?.load()
    }

    private func embedImageView(for url: URL) {
        let image = UIImageView(image: UIImage(contentsOfFile: url.path))
        image.accessibilityIdentifier = "FileDetails.imageView"
        image.accessibilityLabel = files.first?.shownName ?? String(localized: "File", bundle: .core)
        image.isAccessibilityElement = true
        let imageSize = image.frame.size
        let scroll = UIScrollView(frame: contentView.bounds)
        contentView.addSubview(scroll)
        scroll.addSubview(image)
        scroll.pin(inside: contentView)
        scroll.contentSize = imageSize
        scroll.delegate = self
        scroll.maximumZoomScale = UIScreen.main.scale
        scroll.minimumZoomScale = min(1, scroll.bounds.width / imageSize.width)
        scroll.zoomScale = scroll.minimumZoomScale
        scrollViewDidZoom(scroll)
        image.load(url: localURL) // handle gif animation
        doneLoading()
    }

    public func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        return scrollView.subviews.first
    }

    public func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let image = scrollView.subviews[0]
        let x = max(0, (scrollView.bounds.width - image.frame.width) / 2)
        let y = max(0, (scrollView.bounds.height - image.frame.height) / 2)
        scrollView.contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    }

    public func scrollViewDidChangeAdjustedContentInset(_ scrollView: UIScrollView) {
        scrollViewDidZoom(scrollView)
    }
}

extension FileDetailsViewController: QLPreviewControllerDataSource, QLPreviewControllerDelegate {
    func embedQLThumbnail() {
        if let localURL = localURL {
            let request = QLThumbnailGenerator.Request(fileAt: localURL, size: arImageView.bounds.size, scale: UIScreen.main.scale, representationTypes: .thumbnail)
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] thumb, _ in performUIUpdate {
                self?.doneLoading()
                self?.arButton.isHidden = false
                if let image = thumb?.uiImage {
                    self?.arImageView.image = image
                    self?.arImageView.isHidden = false
                }
            } }
        } else {
            doneLoading()
            arButton.isHidden = false
        }
    }

    @IBAction func openQLPreview() {
        let controller = QLPreviewController()
        controller.dataSource = self
        env.router.show(controller, from: self, options: .modal())
    }

    public func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
        return localURL != nil ? 1 : 0
    }

    public func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        return localURL! as NSURL
    }
}

// MARK: - Documents

extension FileDetailsViewController {
    /// Word, PowerPoint, Excel and Apple's own three. Quick Look shows them with all their pages and pictures, and needs no network.
    private static let officeExtensions: Set<String> = ["doc", "docx", "ppt", "pptx", "pps", "ppsx", "xls", "xlsx", "key", "pages", "numbers"]

    private func embedPDFView(for url: URL) {
        guard let viewer = PDFViewerViewController(url: url, userInfoOfLinks: userInfoOfLinks, env: env) else {
            // Not a PDF inside. The web view shows what it can.
            return embedWebView(for: url)
        }
        embed(viewer, in: contentView)
        doneLoading()
    }

    private func embedOfficeView() {
        let controller = QLPreviewController()
        controller.dataSource = self
        // Quick Look wants the size of its own content, and with constraints it pressed this screen flat. So it gets a frame.
        embed(controller, in: contentView) { child, container in
            child.view.translatesAutoresizingMaskIntoConstraints = true
            child.view.autoresizingMask = []
            child.view.frame = container.bounds
        }
        officeView = controller.view
        doneLoading()
    }

    // MARK: Attachment Download Delegate's Methods

    public func coreWebView(_ webView: CoreWebView, didStartDownloadAttachment attachment: CoreWebAttachment) {
        spinnerView.isHidden = false
    }

    public func coreWebView(_ webView: CoreWebView, didFailAttachmentDownload attachment: CoreWebAttachment, with error: any Error) {
        spinnerView.isHidden = true
    }

    public func coreWebView(_ webView: CoreWebView, didFinishAttachmentDownload attachment: CoreWebAttachment) {
        localURL = attachment.url
        shareButton.isEnabled = true
        spinnerView.isHidden = true

        if let type = attachment.contentType?.lowercased(), type.hasPrefix("video/") {

            let videoHTML = """
                <video controls playsinline autoplay preload="auto" >
                    <source src="\(attachment.url.absoluteString)" type="\(type)">
                </video>
            """

            webView.loadHTMLString(videoHTML, baseURL: attachment.url)

        } else if attachment.contentType?.lowercased() == "application/pdf" {
            webView.removeFromSuperview()
            embedPDFView(for: attachment.url)
        } else if Self.officeExtensions.contains(attachment.url.pathExtension.lowercased()) {
            webView.removeFromSuperview()
            embedOfficeView()
        } else {

            webView.loadFileURL(attachment.url, allowingReadAccessTo: attachment.url)
        }
    }
}
