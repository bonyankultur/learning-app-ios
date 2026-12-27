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

import UIKit
import UniformTypeIdentifiers

/// Shares the file that a student handed in, for a page that shows the file without a way to share it.
public final class StudentFileSharer: ObservableObject {

    // MARK: - Outputs

    /// Nil if there is no file.
    @Published public private(set) var title: String?
    @Published public private(set) var isPreparing = false

    // MARK: - Private state

    private struct Source: Equatable {
        let student: StudentFile
        let url: URL
        /// The name that the person gave it.
        let name: String
        /// Only its end counts: it says what kind of file it is.
        let fileName: String
        /// Where the page of the file keeps it, so that it does not come from the server two times.
        let savedURL: URL?
    }

    private let env: AppEnvironment
    private var source: Source?
    private weak var question: UIViewController?
    private let popoverCenter = PopoverCenter()
    private var task: APITask?
    /// So that the answer to a download that was stopped is known.
    private var downloadCount = 0

    public init(env: AppEnvironment) {
        self.env = env
    }

    // MARK: - Inputs

    /// - parameters:
    ///   - file: The one that is open, if the attempt has files.
    ///   - studentName: See `StudentFile`.
    public func show(_ attempt: Submission, file: File?, studentName: String?) {
        let source = makeSource(attempt, file: file, studentName: studentName)
        guard source != self.source else { return }
        cancel()
        self.source = source
        title = source?.student.shareTitle
    }

    public func share(from page: UIViewController) {
        guard let source, !isPreparing else { return }
        question = source.student.askBeforeSharing(from: page, env: env) { [weak self, weak page] in
            // Another file can have been opened since.
            guard let self, let page, self.source == source, !isPreparing else { return }
            prepare(source, for: page)
        }
    }

    /// The teacher is on the page of another student now. The file must not come up there.
    public func cancel() {
        downloadCount += 1
        task?.cancel()
        task = nil
        isPreparing = false
    }

    // MARK: - Private methods

    private func makeSource(_ attempt: Submission, file: File?, studentName: String?) -> Source? {
        switch attempt.type {
        case .online_upload:
            guard let file, let id = file.id, let url = file.url else { return nil }
            let savedURL = env.currentSession.map {
                URL.Directories.temporary.appendingPathComponent("\($0.uniqueID)/\(id)/\(file.filename)")
            }
            return Source(
                student: StudentFile(kind: file.isAudio ? .recording : .file, studentName: studentName),
                url: url,
                name: file.shownName,
                fileName: file.filename,
                savedURL: savedURL
            )
        case .media_recording:
            guard let media = attempt.mediaComment, let url = media.url else { return nil }
            let isAudio = media.mediaType == .audio
            let end = UTType(mimeType: media.contentType)?.preferredFilenameExtension ?? (isAudio ? "m4a" : "mp4")
            return Source(
                student: StudentFile(kind: isAudio ? .recording : .file, studentName: studentName),
                url: url,
                name: media.displayName?.nilIfEmpty ?? String(localized: "Media Recording", bundle: .core),
                fileName: "recording.\(end)",
                savedURL: nil
            )
        default:
            return nil
        }
    }

    private func prepare(_ source: Source, for page: UIViewController) {
        if let savedURL = source.savedURL, FileManager.default.fileExists(atPath: savedURL.path) {
            return open(try? SharedFile(copying: savedURL, name: source.name), from: page)
        }
        isPreparing = true
        downloadCount += 1
        let download = downloadCount
        task = API(urlSession: .shared).makeDownloadRequest(source.url) { [weak self, weak page] url, response, error in
            // The system deletes the file when this block ends, so the copy cannot wait for the main thread.
            let copy = error == nil ? url.flatMap { Self.copy($0, response: response, source: source) } : nil
            performUIUpdate {
                guard let self, let page, self.downloadCount == download else {
                    copy?.remove()
                    return
                }
                self.isPreparing = false
                self.task = nil
                self.open(copy, from: page)
            }
        }
    }

    private static func copy(_ downloaded: URL, response: URLResponse?, source: Source) -> SharedFile? {
        // Instead of a recording the server can also send a web page that says what is wrong.
        let isWebPage = source.savedURL == nil && response?.mimeType == "text/html"
        guard (response as? HTTPURLResponse)?.statusCode ?? 200 < 400, !isWebPage else { return nil }
        let named = downloaded
            .deletingLastPathComponent()
            .appendingPathComponent(Foundation.UUID().uuidString)
            .appendingPathExtension((source.fileName as NSString).pathExtension)
        defer { try? FileManager.default.removeItem(at: named) }
        do {
            try FileManager.default.moveItem(at: downloaded, to: named)
            return try SharedFile(copying: named, name: source.name)
        } catch {
            return nil
        }
    }

    private func open(_ copy: SharedFile?, from page: UIViewController) {
        guard let copy else {
            return page.snackBarOnScreen().showErrorSnack(String(localized: "Could Not Load", bundle: .core))
        }
        if let top = page.presentedViewController {
            // The question does not count: it can still be on its way out when the answer comes.
            guard top === question || top.isBeingDismissed else {
                // The teacher has opened something else during the download. The system shows no second page here, and it does not say so.
                copy.remove()
                return top.snackBarOnScreen().showErrorSnack(String(localized: "Could Not Load", bundle: .core))
            }
            let count = downloadCount
            let willShow = top.transitionCoordinator?.animate(alongsideTransition: nil) { [self] _ in
                // The teacher can have gone to another student or file in this short time.
                if downloadCount == count { show(copy, from: page) } else { copy.remove() }
            }
            if willShow == true { return }
        }
        show(copy, from: page)
    }

    private func show(_ copy: SharedFile, from page: UIViewController) {
        let sheet = copy.makeShareSheet()
        // On an iPad the sheet points at something. The row can be gone by now, so it stands in the middle.
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = page.view
            popover.sourceRect = PopoverCenter.middle(of: page.view)
            popover.permittedArrowDirections = []
            popover.delegate = popoverCenter
        }
        env.router.show(sheet, from: page, options: .modal())
    }
}

/// Keeps a popover in the middle of its page, also when the iPad turns. The system would keep the old place.
final class PopoverCenter: NSObject, UIPopoverPresentationControllerDelegate {

    static func middle(of view: UIView) -> CGRect {
        CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
    }

    func popoverPresentationController(
        _ popoverPresentationController: UIPopoverPresentationController,
        willRepositionPopoverTo rect: UnsafeMutablePointer<CGRect>,
        in view: AutoreleasingUnsafeMutablePointer<UIView>
    ) {
        rect.pointee = Self.middle(of: view.pointee)
    }
}
