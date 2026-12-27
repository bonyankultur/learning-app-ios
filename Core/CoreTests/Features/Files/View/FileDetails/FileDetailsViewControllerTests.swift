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
import XCTest
import QuickLook
@testable import Core
import TestsFoundation
import Combine
import CombineSchedulers

class FileDetailsViewControllerTests: CoreTestCase {
    let file = APIFile.make()
    var context = Context(.course, id: "2")
    var controller: FileDetailsViewController!
    var navigation: UINavigationController!
    private var studentAccessInteractor: StudentAccessInteractorMock!
    private var testScheduler: AnySchedulerOf<DispatchQueue>!

    override func setUp() {
        super.setUp()
        testScheduler = DispatchQueue.immediate.eraseToAnyScheduler()
        studentAccessInteractor = StudentAccessInteractorMock()
        controller = FileDetailsViewController
            .create(
                context: context,
                fileID: "1",
                assignmentID: "3",
                studentAccessInteractor: studentAccessInteractor,
                environment: environment,
                scheduler: testScheduler
            )
        navigation = UINavigationController(rootViewController: controller)
        api.mock(controller.files, value: file)
        api.mockDownload(file.url!.rawValue)
    }

    override func tearDown() {
        super.tearDown()
        if let url = controller.localURL, FileManager.default.fileExists(atPath: url.path) {
            XCTAssertNoThrow(try FileManager.default.removeItem(at: url))
        }
        // The test cases live until all tests have run. A web view of an old page would go on loading and disturb the next ones.
        controller = nil
        navigation = nil
    }

    func testLayout() {
        controller.view.layoutIfNeeded()
        XCTAssertEqual(controller.view.backgroundColor, .backgroundLightest)
        XCTAssertFalse(controller.spinnerView.isHidden)
        XCTAssertFalse(controller.progressView.isHidden)

        XCTAssertEqual(controller.title, file.display_name)
    }

    func test_buttons_whenPageThatOpensTheFileHasAnotherColour_shouldHaveTheColourOfTheSchool() {
        navigation.view.tintColor = .systemBlue

        controller.view.layoutIfNeeded()

        XCTAssertEqual(controller.view.tintColor.hexString, Brand.shared.primary.hexString)
        XCTAssertEqual(controller.contentView.tintColor.hexString, Brand.shared.primary.hexString)
    }

    func test_subtitle_shouldNameCourseAndClass() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("There is no subtitle before iOS 26.") }
        Course.make(from: .make(id: "7", name: "class 1", course_code: "code 1"))
        Course.make(from: .make(id: "2", name: "name 1", course_code: "code 1/some subject"))

        controller.view.layoutIfNeeded()

        XCTAssertEqual(controller.navigationItem.subtitle, "name 1 · class 1")
    }

    func testLastCourseAssignment() {
        controller.view.layoutIfNeeded()
        controller.viewWillAppear(false)
        XCTAssertEqual(controller.env.userDefaults?.submitAssignmentCourseID, "2")
        XCTAssertEqual(controller.env.userDefaults?.submitAssignmentID, "3")

        controller.assignmentID = nil
        controller.context = Context.currentUser
        controller.viewWillAppear(false)
        XCTAssertNil(controller.env.userDefaults?.submitAssignmentCourseID)
        XCTAssertNil(controller.env.userDefaults?.submitAssignmentID)
    }

    func testCancel() throws {
        controller.view.layoutIfNeeded()
        let mock = api.mockDownload(file.url!.rawValue)
        mock.suspend()
        let task = controller.downloadTask
        XCTAssertEqual(task?.state, .running)
        controller.viewWillDisappear(false)
        XCTAssertEqual(task?.state, .canceling)
    }

    func testFileError() {
        api.mock(controller.files, error: NSError.instructureError("Nope"))
        controller.view.layoutIfNeeded()
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "Nope")
    }

    func testDownload() {
        let url = URL.Directories.temporary.appendingPathComponent("\(currentSession.uniqueID)/1/File.jpg")
        XCTAssertNoThrow(try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true))
        FileManager.default.createFile(atPath: url.path, contents: Data())
        controller.view.layoutIfNeeded()
        XCTAssertNil(controller.downloadTask)

        XCTAssertNoThrow(try FileManager.default.removeItem(at: url))
        let mock = api.mockDownload(file.url!.rawValue)
        mock.suspend()
        controller.downloadFile(at: file.url!.rawValue) // restart download without local file

        // Updates progress
        mock.download(didWriteData: 5, totalBytesWritten: 65, totalBytesExpectedToWrite: 100)
        XCTAssertEqual(controller.progressView.progress, 0.65)

        // Overwrites existing file
        FileManager.default.createFile(atPath: url.path, contents: Data())
        let temp = URL.Directories.temporary.appendingPathComponent(UUID.string)
        FileManager.default.createFile(atPath: temp.path, contents: "hi".data(using: .utf8))
        mock.download(didFinishDownloadingTo: temp)
        XCTAssertNil(router.presented) // no error
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertEqual(try? Data(contentsOf: url), "hi".data(using: .utf8))

        // Creates intermediate directories
        XCTAssertNoThrow(try FileManager.default.removeItem(at: url))
        XCTAssertNoThrow(try FileManager.default.removeItem(at: url.deletingLastPathComponent()))
        FileManager.default.createFile(atPath: temp.path, contents: "mkdir -p".data(using: .utf8))
        mock.download(didFinishDownloadingTo: temp)
        XCTAssertNil(router.presented) // no error
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertEqual(try? Data(contentsOf: url), "mkdir -p".data(using: .utf8))

        // Shows errors in file moving
        // temp doesn't exist
        mock.download(didFinishDownloadingTo: temp)
        XCTAssertNotNil(router.presented)
        router.viewControllerCalls = []

        // Doesn't alert cancellations
        mock.complete(withError: NSError(domain: "", code: NSURLErrorCancelled, userInfo: nil))
        XCTAssertNil(router.presented)

        // Does alert other errors
        controller.downloadFile(at: file.url!.rawValue) // restart download
        mock.complete(withError: NSError.instructureError("boo"))
        XCTAssertEqual((router.presented as? UIAlertController)?.message, "boo")
    }

    func mock(_ file: APIFile, contents: Data = Data()) {
        api.mock(controller.files, value: file)
        let url = URL.Directories.temporary.appendingPathComponent("\(currentSession.uniqueID)/1/\(file.filename)")
        XCTAssertNoThrow(try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true))
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: contents))
    }

    func testAudio() {
        mock(APIFile.make(filename: "File.m4a", contentType: "audio/m4a", mime_class: "audio"))
        controller.view.layoutIfNeeded()
        XCTAssertTrue(controller.spinnerView.isHidden)
        XCTAssertTrue(controller.progressView.isHidden)
        XCTAssert(controller.children.first is AudioPlayerViewController)
    }

    func testImage() {
        let file = APIFile.make(filename: "File.heic", contentType: "image/heic", mime_class: "file")
        mock(file)
        controller.view.layoutIfNeeded()
        XCTAssertTrue(controller.spinnerView.isHidden)
        XCTAssertTrue(controller.progressView.isHidden)
        XCTAssert(controller.contentView.subviews.first is UIScrollView)
        XCTAssertEqual(controller.contentView.subviews[0].subviews[0].accessibilityIdentifier, "FileDetails.imageView")
        XCTAssertEqual(controller.contentView.subviews[0].subviews[0].accessibilityLabel, file.display_name)
    }

    func testModel() {
        mock(APIFile.make(filename: "File.usdz", contentType: "model/vnd.usdz+zip", mime_class: "file"))
        controller.view.layoutIfNeeded()
        // The notice of a finished page does not say which page it was, so the test looks at its own.
        waitUntil(20, shouldFail: true) { controller.arButton.isHidden == false }
        XCTAssertTrue(controller.spinnerView.isHidden)
        XCTAssertTrue(controller.progressView.isHidden)
        XCTAssertFalse(controller.arButton.isHidden)
        controller.arButton.sendActions(for: .primaryActionTriggered)
        let preview = router.presented as! QLPreviewController
        XCTAssertEqual(preview.dataSource?.numberOfPreviewItems(in: preview), 1)
        XCTAssertEqual(preview.dataSource?.previewController(preview, previewItemAt: 0) as? URL, controller.localURL)
    }

    func test_pdf_shouldShowInPDFViewer() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "instructure", withExtension: "pdf"))
        mock(APIFile.make(filename: "File.pdf", contentType: "application/pdf", mime_class: "pdf"), contents: try Data(contentsOf: url))

        controller.view.layoutIfNeeded()

        XCTAssertEqual(controller.spinnerView.isHidden, true)
        XCTAssertEqual(controller.progressView.isHidden, true)
        XCTAssertNotNil(controller.children.first as? PDFViewerViewController)
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem, controller.shareButton)
    }

    func test_pdf_whenFileIsNotReadable_shouldShowInWebView() {
        mock(APIFile.make(filename: "File.pdf", contentType: "application/pdf", mime_class: "pdf"))

        controller.view.layoutIfNeeded()

        XCTAssertNotNil(controller.contentView.subviews.first as? CoreWebView)
    }

    func test_officeFile_shouldShowInQuickLook() throws {
        mock(APIFile.make(filename: "File.pptx", contentType: "some type", mime_class: "ppt"))

        controller.view.layoutIfNeeded()

        let preview = try XCTUnwrap(controller.children.first as? QLPreviewController)
        XCTAssertEqual(preview.dataSource?.previewController(preview, previewItemAt: 0) as? URL, controller.localURL)
    }

    func testSVG() {
        mock(APIFile.make(filename: "File.svg", contentType: "image/svg+xml", mime_class: "file"))
        controller.view.layoutIfNeeded()
        XCTAssert(controller.contentView.subviews.first is CoreWebView)
        XCTAssertNotNil(controller.loadObservation)
    }

    func testVideo() {
        mock(APIFile.make(filename: "File.m4v", contentType: "video/m4v", mime_class: "video"))
        controller.view.layoutIfNeeded()
        XCTAssertTrue(controller.spinnerView.isHidden)
        XCTAssertTrue(controller.progressView.isHidden)
        XCTAssert(controller.children.first is AVPlayerViewController)
        XCTAssert(BackgroundVideoPlayer.shared.isConnected)
    }

    func testShare() {
        controller.view.layoutIfNeeded()
        _ = controller.shareButton.target?.perform(controller.shareButton.action, with: controller.shareButton)
        XCTAssert(router.presented is UIActivityViewController)
    }

    func test_share_shouldGiveACopyWithTheNameOfThePersonAndRemoveIt() throws {
        SharedFile.removeAll()
        mock(APIFile.make(display_name: "some name.txt", filename: "some_name.txt", contentType: "text/plain", mime_class: "file"))
        controller.view.layoutIfNeeded()

        _ = controller.shareButton.target?.perform(controller.shareButton.action, with: controller.shareButton)
        let sheet = try XCTUnwrap(router.presented as? UIActivityViewController)

        // WHEN the person chooses an app
        // THEN
        XCTAssertEqual(sharedFileNames, ["some name.txt"])
        XCTAssertEqual(controller.localURL?.lastPathComponent, "some_name.txt")

        // WHEN the person goes back from that app
        sheet.completionWithItemsHandler?(.mail, false, nil, nil)
        // THEN
        XCTAssertEqual(sharedFileNames, ["some name.txt"])

        // WHEN the person closes the sheet
        sheet.completionWithItemsHandler?(nil, false, nil, nil)
        // THEN
        XCTAssertEqual(sharedFileNames, [])
        XCTAssertEqual(try FileManager.default.fileExists(atPath: XCTUnwrap(controller.localURL).path), true)
    }

    private var sharedFileNames: [String] {
        let folders = try? FileManager.default.contentsOfDirectory(at: SharedFile.allCopies, includingPropertiesForKeys: nil)
        return (folders ?? []).flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0.path)) ?? [] }
    }

    func test_shareButtonHidden_whenRestricted() {
        controller.view.layoutIfNeeded()

        XCTAssertFalse(controller.shareButton.isHidden) // visible by default

        studentAccessInteractor.setRestricted(true)

        XCTAssertTrue(controller.shareButton.isHidden)  // hidden after restriction
    }

    func testLocked() {
        let file = APIFile.make(locked_for_user: true, lock_explanation: "Locked, yo.")
        api.mock(controller.files, value: file)
        controller.view.layoutIfNeeded()
        XCTAssertFalse(controller.lockView.isHidden)
        XCTAssertEqual(controller.lockLabel.text, "Locked, yo.")
        controller.viewModules() // not yet accessible from UI
        XCTAssertTrue(router.lastRoutedTo("\(context.pathComponent)/modules"))
    }

    func test_shareButton_whenTeacherOpensFileOfMessage_shouldBeThereOnce() {
        environment.app = .teacher
        controller.canEdit = false

        controller.view.layoutIfNeeded()

        XCTAssertEqual(controller.navigationItem.rightBarButtonItem, controller.shareButton)
        XCTAssertEqual(controller.toolbar.isHidden, true)
    }

    // MARK: - File of a student

    func test_shareButton_whenTheFileIsOfAStudent_shouldAskFirstAndHaveNoLink() throws {
        makeControllerForStudentFile()
        mock(APIFile.make(display_name: "some name.txt", filename: "some_name.txt", contentType: "text/plain", mime_class: "file"))

        controller.view.layoutIfNeeded()
        // THEN
        XCTAssertEqual(controller.toolbar.isHidden, true)
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem, controller.shareButton)

        // WHEN
        _ = controller.shareButton.target?.perform(controller.shareButton.action, with: controller.shareButton)
        // THEN
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.title, "Share the student’s file?")

        // WHEN
        (alert.actions.last as? AlertAction)?.handler?(AlertAction())
        // THEN
        XCTAssertEqual(router.presented is UIActivityViewController, true)
    }

    func test_model_whenTheFileIsOfAStudent_shouldNotOpenTheFullPageOfQuickLook() {
        makeControllerForStudentFile()
        mock(APIFile.make(filename: "File.usdz", contentType: "model/vnd.usdz+zip", mime_class: "file"))

        controller.view.layoutIfNeeded()

        XCTAssertEqual(controller.arButton.isHidden, true)
        XCTAssertEqual(controller.children.first is QLPreviewController, true)
    }

    func test_video_whenTheFileIsOfAStudent_shouldNotOfferPartsOfThePicture() {
        makeControllerForStudentFile()
        mock(APIFile.make(filename: "File.m4v", contentType: "video/m4v", mime_class: "video"))

        controller.view.layoutIfNeeded()

        XCTAssertEqual((controller.children.first as? AVPlayerViewController)?.allowsVideoFrameAnalysis, false)
    }

    func test_buttons_whenTheFileIsBehindALink_shouldDependOnTheOwner() {
        let studentFile = StudentFile.userInfoOfLinks[StudentFile.routeKey] as? StudentFile

        // WHEN the server does not say whose it is
        makeControllerForStudentFile(studentFile)
        controller.view.layoutIfNeeded()
        drainMainQueue()
        // THEN
        XCTAssertEqual(controller.toolbar.isHidden, true)
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem, controller.shareButton)

        // WHEN it is of somebody else
        api.mock(GetFileOwnerRequest(fileID: "1"), value: .init(user: .init(id: "some other id")))
        makeControllerForStudentFile(studentFile)
        controller.view.layoutIfNeeded()
        drainMainQueue()
        // THEN
        XCTAssertEqual(controller.toolbar.isHidden, true)

        // WHEN it is the teacher's own
        api.mock(GetFileOwnerRequest(fileID: "1"), value: .init(user: .init(id: ID(currentSession.userID))))
        makeControllerForStudentFile(studentFile)
        controller.view.layoutIfNeeded()
        // THEN
        waitUntil(5, shouldFail: true) { controller.toolbar.isHidden == false }
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem, controller.editButton)
        XCTAssertEqual(controller.editButton.accessibilityLabel, "Edit")
    }

    func test_link_whenTheFileIsOfAStudent_shouldSayItToTheNextPage() {
        // WHEN
        _ = controller.handleLink(.make("https://some.domain.com/files/2"))
        // THEN
        XCTAssertNil(router.lastUserInfo)

        // WHEN
        makeControllerForStudentFile()
        _ = controller.handleLink(.make("https://some.domain.com/files/2"))
        // THEN
        XCTAssertNotNil(router.lastUserInfo?[StudentFile.routeKey])
    }

    private func makeControllerForStudentFile(_ studentFile: StudentFile? = .init(kind: .file, studentName: nil)) {
        environment.app = .teacher
        controller = .create(context: context, fileID: "1", studentFile: studentFile, environment: environment)
        navigation = UINavigationController(rootViewController: controller)
    }

    func testTeacher() {
        environment.app = .teacher
        controller.canEdit = true
        controller.view.layoutIfNeeded()

        XCTAssertEqual(controller.toolbar.isHidden, false)
        XCTAssert(controller.navigationItem.rightBarButtonItem == controller.editButton)
        _ = controller.editButton.target?.perform(controller.editButton.action)
        XCTAssert(router.lastRoutedTo("\(context.pathComponent)/files/1/edit"))

        _ = controller.toolbarLinkButton.target?.perform(controller.toolbarLinkButton.action)
        XCTAssertEqual(controller.copiedView.isHidden, false)
        XCTAssertEqual(UIPasteboard.general.url, URL(string: "https://canvas.instructure.com/files/1/download"))

        _ = controller.toolbarShareButton.target?.perform(controller.toolbarShareButton.action, with: controller.toolbarShareButton)
        XCTAssert(router.presented is UIActivityViewController)
    }
}
