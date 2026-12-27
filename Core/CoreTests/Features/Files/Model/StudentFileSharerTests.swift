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

@testable import Core
import TestsFoundation
import XCTest

final class StudentFileSharerTests: CoreTestCase {

    private static let testData = (
        name: "some name",
        fileURL: URL.make("https://some.domain.com/some_file"),
        mediaURL: URL.make("https://some.domain.com/some_media")
    )
    private lazy var testData = Self.testData

    private var testee: StudentFileSharer!
    private var page: UIViewController!
    private var saved: URL!

    override func setUp() {
        super.setUp()
        SharedFile.removeAll()
        saved = URL.Directories.temporary.appendingPathComponent("\(currentSession.uniqueID)/7/some_name.m4a")
        page = UIViewController()
        testee = .init(env: environment)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: saved)
        SharedFile.removeAll()
        testee = nil
        page = nil
        saved = nil
        super.tearDown()
    }

    // MARK: - Title

    func test_title_shouldSayWhatKindOfFileItIs() {
        XCTAssertEqual(testee.title, nil)

        // WHEN
        show(makeFile())
        // THEN
        XCTAssertEqual(testee.title, "Share Recording")

        // WHEN
        show(makeFile(filename: "some_name.pdf", contentType: "application/pdf", mimeClass: "pdf"))
        // THEN
        XCTAssertEqual(testee.title, "Share File")

        // WHEN the student recorded it in Canvas
        testee.show(makeMediaSubmission(.audio), file: nil, studentName: nil)
        // THEN
        XCTAssertEqual(testee.title, "Share Recording")

        // WHEN
        testee.show(makeMediaSubmission(.video), file: nil, studentName: nil)
        // THEN
        XCTAssertEqual(testee.title, "Share File")

        // WHEN there is no file
        testee.show(.make(from: .make(submission_type: .online_text_entry)), file: nil, studentName: nil)
        // THEN
        XCTAssertEqual(testee.title, nil)
    }

    // MARK: - Share

    func test_share_whenTheFileIsOnThePhone_shouldAskAndGiveACopyWithItsName() throws {
        try save()
        show(makeFile())

        // WHEN
        testee.share(from: page)
        // THEN
        XCTAssertEqual((router.presented as? UIAlertController)?.title, "Share some’s recording?")
        XCTAssertEqual(sharedFileNames, [])

        // WHEN
        try sayYes()
        // THEN
        XCTAssertEqual(router.presented is UIActivityViewController, true)
        XCTAssertEqual(sharedFileNames, ["my recording.m4a"])
        XCTAssertEqual(testee.isPreparing, false)
    }

    func test_share_whenTheFileIsNotOnThePhone_shouldGetItFirst() throws {
        let download = api.mockDownload(testData.fileURL, value: try makeDownloadedFile())
        download.suspend()
        show(makeFile())

        // WHEN
        testee.share(from: page)
        try sayYes()
        // THEN
        XCTAssertEqual(testee.isPreparing, true)
        XCTAssertEqual(router.presented is UIActivityViewController, false)

        // WHEN
        download.resume()
        // THEN
        waitUntil(5, shouldFail: true) { testee.isPreparing == false }
        XCTAssertEqual(router.presented is UIActivityViewController, true)
        XCTAssertEqual(sharedFileNames, ["my recording.m4a"])
    }

    func test_share_whenItWasRecordedInCanvas_shouldGetItFromThere() throws {
        api.mockDownload(testData.mediaURL, value: try makeDownloadedFile())
        testee.show(makeMediaSubmission(.audio), file: nil, studentName: testData.name)

        testee.share(from: page)
        try sayYes()

        waitUntil(5, shouldFail: true) { router.presented is UIActivityViewController }
        XCTAssertEqual(sharedFileNames.count, 1)
        XCTAssertEqual(sharedFileNames.first?.hasPrefix("my media."), true)
    }

    func test_share_whenTheFileDoesNotCome_shouldSayIt() throws {
        let response = HTTPURLResponse(url: testData.fileURL, statusCode: 500, httpVersion: nil, headerFields: nil)
        api.mockDownload(testData.fileURL, value: try makeDownloadedFile(), response: response)
        show(makeFile())

        testee.share(from: page)
        try sayYes()

        waitUntil(5, shouldFail: true) { page.snackBarOnScreen().visibleSnack != nil }
        XCTAssertEqual(page.snackBarOnScreen().visibleSnack, "Could Not Load")
        XCTAssertEqual(router.presented is UIActivityViewController, false)
        XCTAssertEqual(sharedFileNames, [])
        XCTAssertEqual(testee.isPreparing, false)
    }

    func test_share_whenAnotherFileIsOpenSince_shouldShareNothing() throws {
        let download = api.mockDownload(testData.fileURL, value: try makeDownloadedFile())
        download.suspend()
        show(makeFile())
        testee.share(from: page)
        try sayYes()

        // WHEN
        show(makeFile(id: "8", filename: "some_name.pdf", contentType: "application/pdf", mimeClass: "pdf"))
        // THEN
        XCTAssertEqual(testee.isPreparing, false)

        // WHEN
        download.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(router.presented is UIActivityViewController, false)
        XCTAssertEqual(sharedFileNames, [])
    }

    func test_share_whenAnotherFileOpensDuringTheQuestion_shouldShareNothing() throws {
        try save()
        show(makeFile())
        testee.share(from: page)

        show(makeFile(id: "8", filename: "some_name.pdf", contentType: "application/pdf", mimeClass: "pdf"))
        try sayYes()

        XCTAssertEqual(router.presented is UIActivityViewController, false)
        XCTAssertEqual(testee.isPreparing, false)
        XCTAssertEqual(sharedFileNames, [])
    }

    func test_share_whenAnotherPageIsOnTopByNow_shouldSayThatItDidNotCome() throws {
        let covered = PageUnderAnother()
        let top = UIViewController()
        page = covered
        let download = api.mockDownload(testData.fileURL, value: try makeDownloadedFile())
        download.suspend()
        show(makeFile())
        testee.share(from: page)
        try sayYes()

        covered.top = top
        download.resume()

        waitUntil(5, shouldFail: true) { top.snackBarOnScreen().visibleSnack != nil }
        XCTAssertEqual(top.snackBarOnScreen().visibleSnack, "Could Not Load")
        XCTAssertEqual(router.presented is UIActivityViewController, false)
        XCTAssertEqual(sharedFileNames, [])
    }

    func test_share_whenTheQuestionIsStillOnItsWayOut_shouldStillShare() throws {
        try save()
        let covered = PageUnderAnother()
        page = covered
        show(makeFile())
        testee.share(from: page)

        covered.top = router.presented
        try sayYes()

        XCTAssertEqual(router.presented is UIActivityViewController, true)
        XCTAssertEqual(sharedFileNames, ["my recording.m4a"])
    }

    func test_share_whenTheTeacherLeavesWhileTheQuestionCloses_shouldShareNothing() throws {
        try save()
        let covered = PageUnderAnother()
        let closing = ClosingPage()
        page = covered
        show(makeFile())
        testee.share(from: page)
        covered.top = closing

        // WHEN
        try sayYes()
        // THEN the sheet waits
        XCTAssertEqual(router.presented is UIActivityViewController, false)

        // WHEN
        testee.cancel()
        closing.coordinator.finish()
        // THEN
        XCTAssertEqual(router.presented is UIActivityViewController, false)
        XCTAssertEqual(sharedFileNames, [])

        // WHEN the teacher stays
        testee.share(from: page)
        try sayYes()
        closing.coordinator.finish()
        // THEN
        XCTAssertEqual(router.presented is UIActivityViewController, true)
    }

    func test_cancel_whenTheQuestionIsStillOpen_shouldNotStopALaterYes() throws {
        try save()
        show(makeFile())
        testee.share(from: page)

        testee.cancel()
        try sayYes()

        XCTAssertEqual(router.presented is UIActivityViewController, true)
    }

    // MARK: - iPad

    func test_popoverCenter_whenTheIPadTurns_shouldMoveToTheNewMiddle() {
        let popover = UIPopoverPresentationController(presentedViewController: UIViewController(), presenting: nil)
        var view = UIView(frame: CGRect(x: 0, y: 0, width: 820, height: 1180))
        var place = CGRect(x: 590, y: 410, width: 0, height: 0)

        PopoverCenter().popoverPresentationController(popover, willRepositionPopoverTo: &place, in: &view)

        XCTAssertEqual(place, CGRect(x: 410, y: 590, width: 0, height: 0))
    }

    // MARK: - Private helpers

    private final class ClosingPage: UIViewController {
        let coordinator = CoordinatorMock()
        override var isBeingDismissed: Bool { true }
        override var transitionCoordinator: UIViewControllerTransitionCoordinator? { coordinator }
    }

    private final class PageUnderAnother: UIViewController {
        var top: UIViewController?
        override var presentedViewController: UIViewController? { top }
    }

    private func makeFile(
        id: String = "7",
        filename: String = "some_name.m4a",
        contentType: String = "audio/mp4",
        mimeClass: String = "audio"
    ) -> File {
        File.save(.make(
            id: ID(id),
            display_name: "my recording",
            filename: filename,
            contentType: contentType,
            url: testData.fileURL,
            mime_class: mimeClass
        ), in: databaseClient)
    }

    private func makeMediaSubmission(_ type: MediaCommentType) -> Submission {
        .make(from: .make(
            media_comment: .make(content_type: "\(type.rawValue)/mp4", display_name: "my media", media_type: type, url: testData.mediaURL),
            submission_type: .media_recording
        ))
    }

    private func show(_ file: File) {
        testee.show(.make(from: .make(submission_type: .online_upload)), file: file, studentName: testData.name)
    }

    private func sayYes(file: StaticString = #filePath, line: UInt = #line) throws {
        let alert = try XCTUnwrap(router.presented as? UIAlertController, file: file, line: line)
        (alert.actions.last as? AlertAction)?.handler?(AlertAction())
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: saved.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("some sound".utf8).write(to: saved)
    }

    private func makeDownloadedFile() throws -> URL {
        let url = URL.Directories.temporary.appendingPathComponent(Foundation.UUID().uuidString).appendingPathExtension("tmp")
        try Data("some sound".utf8).write(to: url)
        return url
    }

    private var sharedFileNames: [String] {
        let folders = try? FileManager.default.contentsOfDirectory(at: SharedFile.allCopies, includingPropertiesForKeys: nil)
        return (folders ?? []).flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0.path)) ?? [] }
    }
}

private final class CoordinatorMock: NSObject, UIViewControllerTransitionCoordinator {
    private var completions: [(UIViewControllerTransitionCoordinatorContext) -> Void] = []

    func finish() {
        let completions = completions
        self.completions = []
        completions.forEach { $0(self) }
    }

    func animate(
        alongsideTransition animation: ((UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((UIViewControllerTransitionCoordinatorContext) -> Void)?
    ) -> Bool {
        completion.map { completions.append($0) }
        return true
    }

    func animateAlongsideTransition(
        in view: UIView?,
        animation: ((UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((UIViewControllerTransitionCoordinatorContext) -> Void)?
    ) -> Bool {
        animate(alongsideTransition: animation, completion: completion)
    }

    func notifyWhenInteractionEnds(_ handler: @escaping (UIViewControllerTransitionCoordinatorContext) -> Void) {}
    func notifyWhenInteractionChanges(_ handler: @escaping (UIViewControllerTransitionCoordinatorContext) -> Void) {}

    let isAnimated = true
    let presentationStyle = UIModalPresentationStyle.none
    let initiallyInteractive = false
    let isInterruptible = false
    let isInteractive = false
    let isCancelled = false
    let transitionDuration: TimeInterval = 0
    let percentComplete: CGFloat = 1
    let completionVelocity: CGFloat = 1
    let completionCurve = UIView.AnimationCurve.linear
    let containerView = UIView()
    let targetTransform = CGAffineTransform.identity

    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? { nil }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { nil }
}
