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

@testable import Core
import TestsFoundation
import VisionKit
import XCTest
import PhotosUI
import QuickLook

class FilePickerViewControllerTests: CoreTestCase, FilePickerControllerDelegate {
    var cancelled = false
    func cancel(_: FilePickerViewController) {
        cancelled = true
    }

    var submitted = false
    func submit(_: FilePickerViewController) {
        submitted = true
    }

    var retried = false
    func retry(_: FilePickerViewController) {
        retried = true
    }

    func canSubmit(_: FilePickerViewController) -> Bool {
        return true
    }

    let batchID = "1"

    lazy var controller = FilePickerViewController
        .create(env: environment, batchID: batchID, avPermissionInteractor: AVPermissionInteractorAlwaysGranted())

    func testLayout() {
        let navigation = UINavigationController(rootViewController: controller)
        controller.view.layoutIfNeeded()
        controller.viewWillAppear(false)
        XCTAssertEqual(controller.view.backgroundColor, .backgroundLightest)
        XCTAssertTrue(controller.progressView.isHidden)
        XCTAssertEqual(controller.toolbarItems?.count, 4)
        XCTAssertEqual(navigation.navigationBar.barTintColor, .backgroundLightest)
    }

    func testDocument() {
        let url = URL.Directories.temporary.appendingPathComponent("FilePickerViewControllerTests-document.txt")
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: "hello".data(using: .utf8)))

        controller.delegate = self
        controller.view.layoutIfNeeded()
        controller.select(source: .files)
        let picker = router.presented as! UIDocumentPickerViewController
        picker.delegate?.documentPicker?(picker, didPickDocumentsAt: [url])

        let index = IndexPath(row: 0, section: 0)
        var row = controller.tableView.cellForRow(at: index) as? FilePickerCell
        XCTAssertEqual(row?.accessibilityIdentifier, "FilePickerListItem.0")
        XCTAssertEqual(row?.subtitleLabel.text, "5 bytes")

        let submitItem = controller.navigationItem.rightBarButtonItem
        _ = submitItem?.target?.perform(submitItem?.action)
        XCTAssertTrue(submitted)

        // Progress
        UploadManager.shared.viewContext.performAndWait {
            let file = controller.files.first!
            file.taskID = "1"
            file.bytesSent = 2
            try? UploadManager.shared.viewContext.save()
        }
        XCTAssertEqual(controller.progressView.progress, 2 / 5)
        XCTAssertEqual(controller.toolbarItems?.first?.customView?.accessibilityLabel, "Submitting...")
        let cancelItem = controller.toolbarItems?.last
        XCTAssertEqual(cancelItem?.title, controller.cancelButtonTitle)

        _ = cancelItem?.target?.perform(cancelItem?.action)
        waitUntil(5, shouldFail: true) { controller.files.first?.uploadError != nil }
        XCTAssertFalse(cancelled)
        XCTAssertFalse(router.presented is UIAlertController)
        XCTAssertEqual(controller.files.count, 1)
        row = controller.tableView.cellForRow(at: index) as? FilePickerCell
        XCTAssertEqual(row?.subtitleLabel.text, "You canceled the submission.")
        XCTAssertEqual(controller.toolbarItems?.compactMap(\.title), ["Delete", "Retry"])

        // Error
        UploadManager.shared.viewContext.performAndWait {
            let file = controller.files.first!
            file.taskID = nil
            file.uploadError = "Oops"
            try? UploadManager.shared.viewContext.save()
        }
        row = controller.tableView.cellForRow(at: index) as? FilePickerCell
        XCTAssertEqual(row?.subtitleLabel.text, "The file could not be uploaded. It is still here.")

        // Retry
        let retryItem = controller.toolbarItems?[2]
        XCTAssertEqual(retryItem?.title, "Retry")
        (retryItem?.customView as? UIButton)?.sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(retried)
    }

    func testImage() {
        controller.view.layoutIfNeeded()
        controller.select(source: .camera)
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            XCTAssertEqual((router.presented as? UIImagePickerController)?.sourceType, .camera)
        } else {
            XCTAssertNil(router.presented)
        }
        controller.select(source: .library)
        XCTAssert(router.presented is PHPickerViewController)

        // PHPickerResult has no public initializer, so we test through add(_:source:)
        // which is the same path handlePickedImage ultimately calls
        let url = try! UIImage.addLine.normalize().write()
        controller.add(url, source: .library)

        let index = IndexPath(row: 0, section: 0)
        let row = controller.tableView.cellForRow(at: index) as? FilePickerCell
        XCTAssertEqual(row?.accessibilityIdentifier, "FilePickerListItem.0")
        XCTAssertEqual(row?.subtitleLabel.text?.contains(" KB"), true)

        UploadManager.shared.viewContext.performAndWait {
            let file = controller.files.first!
            file.taskID = "1"
            file.bytesSent = 100
            try? UploadManager.shared.viewContext.save()
        }

        let doneItem = controller.navigationItem.rightBarButtonItem
        XCTAssertEqual(doneItem?.title, "Dismiss")
        XCTAssertNoThrow(doneItem?.target?.perform(doneItem?.action))
    }

    func testDocumentScan() {
        controller.sources = [.documentScan]
        controller.view.layoutIfNeeded()
        controller.select(source: .documentScan)

        XCTAssertNil(router.presented)
    }

    func test_documentScan_whenNoPictureIsTaken_shouldBecomeAPDF() {
        XCTAssertEqual(controller.shouldMergeScannedImagesIntoPDF, false)

        controller.checksKindOfFiles = true
        controller.allowedExtensions = { ["pdf", "docx"] }
        XCTAssertEqual(controller.shouldMergeScannedImagesIntoPDF, true)

        controller.allowedExtensions = { ["pdf", "jpg"] }
        XCTAssertEqual(controller.shouldMergeScannedImagesIntoPDF, false)
    }

    func test_sources_whenTheyChangeOnTheOpenPage_shouldChangeTheButtons() {
        controller.sources = [.files]
        controller.view.layoutIfNeeded()
        XCTAssertEqual(sourceButtons, ["FilePicker.filesButton"])

        controller.sources = [.files, .library]

        XCTAssertEqual(sourceButtons, ["FilePicker.libraryButton", "FilePicker.filesButton"])
    }

    private var sourceButtons: [String] {
        controller.toolbarItems?.compactMap(\.accessibilityIdentifier) ?? []
    }

    func test_viewDidAppear_whenStartsWithRecorder_shouldShowTheRecorderOnlyOnce() {
        controller.startsWithRecorder = true
        controller.view.layoutIfNeeded()

        controller.viewDidAppear(false)
        XCTAssertEqual(router.presented is AudioRecorderViewController, true)
        XCTAssertEqual(router.viewControllerCalls.count, 1)

        controller.viewDidAppear(false)
        XCTAssertEqual(router.viewControllerCalls.count, 1)
    }

    func test_wrongKindOfFile_shouldBeMarkedBeforeItGoesOut() throws {
        // Without it the button is never on, and the test would prove nothing.
        controller.delegate = self
        controller.checksKindOfFiles = true
        controller.allowedExtensions = { ["pdf", "png"] }
        controller.view.layoutIfNeeded()
        let url = URL.Directories.temporary.appendingPathComponent("FilePickerViewControllerTests-kind.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)

        // WHEN
        controller.add(url, source: .files)
        waitUntil(5, shouldFail: true) { controller.files.count == 1 }
        controller.update()
        controller.submit()
        // THEN
        let cell = controller.tableView.dataSource?.tableView(controller.tableView, cellForRowAt: IndexPath(row: 0, section: 0)) as? FilePickerCell
        XCTAssertEqual(cell?.subtitleLabel.text, "The assignment takes pdf or png.")
        XCTAssertEqual(cell?.removeButton.isHidden, false)
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.isEnabled, false)
        XCTAssertEqual(submitted, false)

        // WHEN the assignment takes it
        controller.allowedExtensions = { ["pdf", "TXT"] }
        controller.update()
        // THEN
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.isEnabled, true)
    }

    func test_wrongKindOfFile_shouldAskForTheKindsOneTime() throws {
        // Without it the button is never on, and the test would prove nothing.
        controller.delegate = self
        var kinds = ["pdf"]
        var completions: [() -> Void] = []
        controller.checksKindOfFiles = true
        controller.allowedExtensions = { kinds }
        controller.askForKindsOfFiles = { completions.append($0) }
        controller.view.layoutIfNeeded()
        XCTAssertEqual(completions.count, 0)
        let url = URL.Directories.temporary.appendingPathComponent("FilePickerViewControllerTests-ask.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)

        // WHEN
        controller.add(url, source: .files)
        waitUntil(5, shouldFail: true) { controller.files.count == 1 }
        controller.update()
        controller.update()
        // THEN
        XCTAssertEqual(completions.count, 1)
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.isEnabled, false)

        // WHEN the teacher has added the kind
        kinds.append("txt")
        completions.first?()
        // THEN
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.isEnabled, true)
    }

    // MARK: - Question for the kinds

    private static let testData = (
        date: Date.make(year: 2025, month: 9, day: 15),
        secondsBetweenQuestions: TimeInterval(30)
    )

    func test_askForKinds_whenThePageOpens_shouldAsk() {
        let questions = openPageThatAsks()

        XCTAssertEqual(questions.count, 1)
    }

    func test_askForKinds_whenTheAppComesBack_shouldAsk() {
        let questions = openPageThatAsks()
        questions.answer()
        passTime()

        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)

        XCTAssertEqual(questions.count, 2)
    }

    func test_askForKinds_whenAPickerCloses_shouldAsk() throws {
        let questions = openPageThatAsks()

        // WHEN the files close without a choice
        questions.answer()
        passTime()
        controller.select(source: .files)
        let documents = try XCTUnwrap(router.presented as? UIDocumentPickerViewController)
        documents.delegate?.documentPickerWasCancelled?(documents)
        // THEN
        XCTAssertEqual(questions.count, 2)

        // WHEN the files close with a choice
        questions.answer()
        passTime()
        documents.delegate?.documentPicker?(documents, didPickDocumentsAt: [])
        // THEN
        XCTAssertEqual(questions.count, 3)

        // WHEN the library closes with a swipe
        questions.answer()
        passTime()
        controller.select(source: .library)
        let library = try XCTUnwrap(router.presented as? PHPickerViewController)
        let presentation = try XCTUnwrap(library.presentationController)
        presentation.delegate?.presentationControllerDidDismiss?(presentation)
        // THEN
        XCTAssertEqual(questions.count, 4)

        // WHEN the library closes with its button
        questions.answer()
        passTime()
        library.delegate?.picker(library, didFinishPicking: [])
        // THEN
        XCTAssertEqual(questions.count, 5)
    }

    func test_askForKinds_whenAQuestionIsOpen_shouldNotAskAnotherOne() {
        let questions = openPageThatAsks()
        passTime()

        // WHEN
        controller.viewDidAppear(false)
        // THEN
        XCTAssertEqual(questions.count, 1)

        // WHEN
        questions.answer()
        controller.viewDidAppear(false)
        // THEN
        XCTAssertEqual(questions.count, 2)
    }

    func test_askForKinds_whenTheLastQuestionIsNew_shouldWait() {
        let questions = openPageThatAsks()
        questions.answer()

        // WHEN
        Clock.mockNow(Self.testData.date.addingTimeInterval(Self.testData.secondsBetweenQuestions - 1))
        controller.viewDidAppear(false)
        // THEN
        XCTAssertEqual(questions.count, 1)

        // WHEN
        Clock.mockNow(Self.testData.date.addingTimeInterval(Self.testData.secondsBetweenQuestions))
        controller.viewDidAppear(false)
        // THEN
        XCTAssertEqual(questions.count, 2)
    }

    func test_askForKinds_whenThePageDoesNotCheckTheKinds_shouldNotAsk() {
        let questions = openPageThatAsks(checksKindOfFiles: false)

        XCTAssertEqual(questions.count, 0)
    }

    func test_askForKinds_whenAKindIsAdded_shouldChangeTheButtonsAndKeepTheFiles() throws {
        controller.sources = [.files]
        let questions = openPageThatAsks()
        try chooseFile(named: "FilePickerViewControllerTests-added.txt")
        let files = controller.files.all

        questions.answer { [controller] in controller.sources = [.files, .library] }

        XCTAssertEqual(sourceButtons, ["FilePicker.libraryButton", "FilePicker.filesButton"])
        XCTAssertEqual(controller.files.count, 1)
        XCTAssertEqual(controller.files.all, files)
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.isEnabled, true)
    }

    func test_askForKinds_whenAKindIsRemoved_shouldMarkTheFileThatNoLongerFits() throws {
        let questions = openPageThatAsks()
        try chooseFile(named: "FilePickerViewControllerTests-removed.txt")
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.isEnabled, true)

        questions.answer { [controller] in controller.allowedExtensions = { ["pdf", "png"] } }

        XCTAssertEqual(controller.files.count, 1)
        let file = try XCTUnwrap(controller.files.first)
        XCTAssertEqual(try row(of: file).subtitleLabel.text, "The assignment takes pdf or png.")
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.isEnabled, false)
    }

    /// Keeps the questions of the page, so that a test can say when the answer comes.
    private final class Questions {
        private(set) var count = 0
        private var completion: (() -> Void)?

        func ask(_ completion: @escaping () -> Void) {
            count += 1
            self.completion = completion
        }

        func answer(change: () -> Void = {}) {
            change()
            let lastCompletion = completion
            completion = nil
            lastCompletion?()
        }
    }

    private func openPageThatAsks(checksKindOfFiles: Bool = true) -> Questions {
        Clock.mockNow(Self.testData.date)
        addTeardownBlock { Clock.reset() }
        let questions = Questions()
        controller.delegate = self
        controller.checksKindOfFiles = checksKindOfFiles
        controller.allowedExtensions = { ["pdf", "txt"] }
        controller.askForKindsOfFiles = { questions.ask($0) }
        controller.view.layoutIfNeeded()
        controller.viewDidAppear(false)
        return questions
    }

    private func passTime() {
        Clock.mockNow(Clock.now.addingTimeInterval(Self.testData.secondsBetweenQuestions))
    }

    private func chooseFile(named name: String) throws {
        let url = URL.Directories.temporary.appendingPathComponent(name)
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        controller.add(url, source: .files)
        waitUntil(5, shouldFail: true) { controller.files.count == 1 }
        controller.update()
    }

    func test_keepsUnsentWork_shouldBeFalseWhenAFileIsChosen() throws {
        controller.view.layoutIfNeeded()
        XCTAssertEqual(controller.keepsUnsentWork, true)

        let url = URL.Directories.temporary.appendingPathComponent("FilePickerViewControllerTests-unsent.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        controller.add(url, source: .files)

        waitUntil(5, shouldFail: true) { controller.keepsUnsentWork == false }
    }

    func test_add_whenAnotherAccountIsOpenSince_shouldGiveTheFileToThePersonOfThePage() throws {
        let url = URL.Directories.temporary.appendingPathComponent("FilePickerViewControllerTests-owner.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        controller.view.layoutIfNeeded()

        environment.currentSession = .make(userID: "some other id")
        controller.add(url, source: .files)

        let files: [File] = UploadManager.shared.viewContext.fetch()
        XCTAssertEqual(files.map(\.userID), [currentSession.userID])
        XCTAssertEqual(controller.files.count, 1)
    }

    func testRemoveFile() {
        let url = URL.Directories.temporary.appendingPathComponent("FilePickerViewControllerTests-document.txt")
        controller.view.layoutIfNeeded()

        controller.add(url, source: .files)
        let index = IndexPath(row: 0, section: 0)
        let row = controller.tableView.cellForRow(at: index) as? FilePickerCell
        XCTAssertEqual(row?.removeButton.isHidden, false)
        XCTAssertEqual(row?.removeButton.accessibilityLabel, "Remove FilePickerViewControllerTests-document.txt")

        row?.removeTapped()
        let alert = router.presented as? UIAlertController
        XCTAssertEqual(alert?.title, "Remove File")
        (alert?.actions[1] as? AlertAction)?.handler?(AlertAction())

        XCTAssertEqual((UploadManager.shared as? MockUploadManager)?.cancelWasCalled, true)
    }

    func test_removeButton_whenTheServerHasNamedTheFile_shouldSayTheNameOfTheRow() throws {
        let url = URL.Directories.temporary.appendingPathComponent("some name 2.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        controller.view.layoutIfNeeded()
        controller.add(url, source: .files)
        waitUntil(5, shouldFail: true) { controller.files.count == 1 }
        let file = try XCTUnwrap(controller.files.first)

        file.filename = "some_name_2.txt"

        let shownRow = try row(of: file)
        XCTAssertEqual(shownRow.nameLabel.text, "some name 2.txt")
        XCTAssertEqual(shownRow.removeButton.accessibilityLabel, "Remove some name 2.txt")
    }

    // MARK: - Work that did not go out

    func test_failedFiles_shouldBeDeletedOnlyAfterQuestion() throws {
        try showFailedFile(error: "some error")

        // WHEN
        try tap(toolbarItem: 0, title: "Delete")
        // THEN
        XCTAssertEqual(cancelled, false)

        // WHEN
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.actions.map(\.title), ["Cancel", "Delete"])
        let action = try XCTUnwrap(alert.actions.last as? AlertAction)
        action.handler?(action)
        // THEN
        XCTAssertEqual(cancelled, true)
    }

    func test_failedFiles_whenOneIsOnTheServer_shouldMarkOnlyTheOther() throws {
        let file = try showFailedFile(error: "some error")
        file.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
        let otherFile = try showFailedFile(error: "some error")
        otherFile.context = file.context
        otherFile.uploadError = nil
        otherFile.id = "42"
        try UploadManager.shared.viewContext.save()

        let failed = try row(of: file)
        XCTAssertEqual(failed.subtitleLabel.text, "The file could not be uploaded. It is still here.")
        XCTAssertEqual(failed.errorIcon.isHidden, false)
        let ready = try row(of: otherFile)
        XCTAssertEqual(ready.subtitleLabel.text, "Ready to hand in.")
        XCTAssertEqual(ready.errorIcon.isHidden, true)
        XCTAssertEqual(headline, nil)

        // WHEN both are there, and only the hand-in has failed
        file.id = "7"
        try UploadManager.shared.viewContext.save()
        // THEN
        XCTAssertEqual(headline, "The submission did not arrive. The files are still here.")
        XCTAssertEqual(try row(of: file).errorIcon.isHidden, true)
        XCTAssertEqual(try row(of: file).subtitleLabel.text, "Ready to hand in.")
    }

    private var headline: String? {
        let header = controller.tableView(controller.tableView, viewForHeaderInSection: 0) as? UITableViewHeaderFooterView
        return (header?.contentConfiguration as? UIListContentConfiguration)?.text
    }

    private func row(of file: File) throws -> FilePickerCell {
        let index = try XCTUnwrap(controller.files.all.firstIndex(of: file))
        return try XCTUnwrap(controller.tableView(controller.tableView, cellForRowAt: IndexPath(row: index, section: 0)) as? FilePickerCell)
    }

    func test_deletedFile_whenItMustBeReplaced_shouldLeaveThePageOpenForAnotherOne() throws {
        for reason in [KeptReason.tooLarge, .wrongKindOfFile] {
            controller.canChooseOtherFile = true
            controller.sources = [.files, .library]
            let file = try showFailedFile(error: reason.text)
            XCTAssertEqual(controller.toolbarItems?.compactMap(\.title), ["Delete"])

            // WHEN
            try deleteAfterQuestion(message: "Do you want to delete what is not handed in?")
            // The upload manager of the tests deletes nothing itself.
            UploadManager.shared.viewContext.delete(file)
            try UploadManager.shared.viewContext.save()

            // THEN
            XCTAssertEqual((UploadManager.shared as? MockUploadManager)?.cancelWasCalled, true)
            XCTAssertEqual(cancelled, false)
            XCTAssertEqual(controller.emptyView.isHidden, false)
            XCTAssertEqual(controller.toolbarItems?.compactMap(\.title).filter { !$0.isEmpty }, ["Library", "Files"])
        }
    }

    func test_deletedFile_whenThereAreOthers_shouldKeepThemAsChosenFiles() throws {
        controller.canChooseOtherFile = true
        let file = try showFailedFile(error: KeptReason.tooLarge.text)
        let otherFile = try showFailedFile(error: "some error")
        otherFile.id = "some id"
        otherFile.bytesSent = 9
        otherFile.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
        try UploadManager.shared.viewContext.save()

        try deleteAfterQuestion(message: "Are you sure you want to remove this file?")
        UploadManager.shared.viewContext.delete(file)
        try UploadManager.shared.viewContext.save()

        XCTAssertEqual(controller.files.all, [otherFile])
        XCTAssertEqual(otherFile.uploadError, nil)
        // The next try does not upload it again
        XCTAssertEqual(otherFile.id, "some id")
        XCTAssertEqual(otherFile.waitsForAnotherFile, true)
        XCTAssertEqual(controller.progressView.isHidden, true)
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.title, "Submit")
        // It can be the only copy, so "Cancel" asks.
        let shownPages = router.viewControllerCalls.count
        let cancelButton = try XCTUnwrap(controller.navigationItem.leftBarButtonItem)
        _ = cancelButton.target?.perform(cancelButton.action)
        XCTAssertEqual(router.viewControllerCalls.count, shownPages + 1)
        XCTAssertEqual(router.presented is UIAlertController, true)
        XCTAssertEqual(cancelled, false)
    }

    func test_cancel_whenAFileComesFromAFailedHandIn_shouldAskAlsoOnANewPage() throws {
        // WHEN the file was only chosen
        let file = try showFailedFile(error: "some error")
        file.uploadError = nil
        try UploadManager.shared.viewContext.save()
        // THEN
        XCTAssertEqual(controller.navigationItem.leftBarButtonItem?.action, #selector(FilePickerViewController.cancelClicked))

        // WHEN it was in a hand-in before
        file.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
        try UploadManager.shared.viewContext.save()
        // THEN
        XCTAssertEqual(controller.navigationItem.leftBarButtonItem?.action, #selector(FilePickerViewController.deleteClicked))
    }

    func test_removedFile_whenItWasTheOnlyFault_shouldLeaveThePageOpenForAnotherOne() throws {
        controller.canChooseOtherFile = true
        controller.sources = [.files, .library]
        let file = try showFailedFile(error: KeptReason.tooLarge.text)
        let otherFile = try showFailedFile(error: "some error")
        otherFile.uploadError = nil
        otherFile.id = "some id"
        for file in [file, otherFile] { file.context = .submission(courseID: "1", assignmentID: "2", comment: nil) }
        try UploadManager.shared.viewContext.save()

        // WHEN
        controller.removeFile(file)
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        let action = try XCTUnwrap(alert.actions.last as? AlertAction)
        action.handler?(action)
        // The upload manager of the tests deletes nothing itself.
        UploadManager.shared.viewContext.delete(file)
        try UploadManager.shared.viewContext.save()

        // THEN
        XCTAssertEqual(otherFile.waitsForAnotherFile, true)
        XCTAssertEqual(controller.toolbarItems?.compactMap(\.title).filter { !$0.isEmpty }, ["Library", "Files"])
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.title, "Submit")

        // WHEN the pupil closes the page and opens it again
        let newPage = FilePickerViewController.create(env: environment, batchID: batchID)
        newPage.sources = [.files, .library]
        newPage.delegate = self
        newPage.loadViewIfNeeded()
        // THEN
        XCTAssertEqual(newPage.files.all, [otherFile])
        XCTAssertEqual(newPage.toolbarItems?.compactMap(\.title).filter { !$0.isEmpty }, ["Library", "Files"])
        XCTAssertEqual(newPage.navigationItem.leftBarButtonItem?.action, #selector(FilePickerViewController.deleteClicked))
    }

    func test_deletedFile_whenThePageCannotTakeAnotherOne_shouldCloseThePage() throws {
        controller.canChooseOtherFile = false
        try showFailedFile(error: KeptReason.tooLarge.text)

        try deleteAfterQuestion(message: "Do you want to delete what is not handed in?")

        XCTAssertEqual(cancelled, true)
    }

    private func deleteAfterQuestion(message: String) throws {
        try tap(toolbarItem: 0, title: "Delete")
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, message)
        let action = try XCTUnwrap(alert.actions.last as? AlertAction)
        action.handler?(action)
    }

    func test_failedFiles_whenAppSendsThemDuringTheQuestion_shouldNotBeDeleted() throws {
        let file = try showFailedFile(error: "some error")
        try tap(toolbarItem: 0, title: "Delete")
        let alert = try XCTUnwrap(router.presented as? UIAlertController)

        file.uploadError = nil
        file.taskID = "some task"
        try UploadManager.shared.viewContext.save()
        let action = try XCTUnwrap(alert.actions.last as? AlertAction)
        action.handler?(action)

        XCTAssertEqual(cancelled, false)
    }

    func test_buttons_shouldFollowTheWayOfTheFiles() throws {
        let file = try showFailedFile(error: "some error")
        controller.cancelButtonTitle = "some title"

        // WHEN it is sent again, also a second time
        for _ in 1...2 {
            file.uploadError = nil
            file.taskID = "some task"
            try UploadManager.shared.viewContext.save()
            // THEN
            XCTAssertEqual(controller.toolbarItems?.compactMap(\.title), ["some title"])
            XCTAssertEqual(cell?.removeButton.isHidden, true)

            file.uploadError = "some error"
            file.taskID = nil
            try UploadManager.shared.viewContext.save()
            XCTAssertEqual(controller.toolbarItems?.compactMap(\.title), ["Delete", "Retry"])
        }

        // WHEN the server has the file and gets the hand-in
        file.uploadError = nil
        file.taskID = "some task"
        file.id = "some id"
        try UploadManager.shared.viewContext.save()
        // THEN
        XCTAssertEqual(controller.toolbarItems?.compactMap(\.title), [])
        XCTAssertEqual(controller.toolbarItems?.compactMap { $0.customView?.accessibilityLabel }, ["Submitting..."])
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.title, "Dismiss")
    }

    func test_buttonsOfFailedWork_shouldHaveTheSameHeight() throws {
        try showFailedFile(error: "some error")

        let buttons = controller.toolbarItems?.compactMap { $0.customView as? UIButton } ?? []
        let heights = buttons.map { $0.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height }

        XCTAssertEqual(buttons.map(\.accessibilityIdentifier), ["FilePicker.cancelButton", "FilePicker.retryButton"])
        XCTAssertEqual(heights.first, heights.last)
        XCTAssertGreaterThanOrEqual(heights.first ?? 0, 44)
    }

    func test_removeButton_shouldShowOnlyBesideOneOfSeveralFailedFiles() throws {
        try showFailedFile(error: "some error")
        XCTAssertEqual(cell?.removeButton.isHidden, true)

        let url = URL.Directories.temporary.appendingPathComponent("FilePickerViewControllerTests-other.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        _ = try UploadManager.shared.add(url: url, batchID: batchID)
        try UploadManager.shared.viewContext.save()

        XCTAssertEqual(controller.files.count, 2)
        XCTAssertEqual(cell?.removeButton.isHidden, false)
    }

    func test_keptHandIn_whenThereIsNewerOne_shouldOfferToSendItAnyway() throws {
        try showFailedFile(error: KeptReason.newerSubmission.text)

        XCTAssertEqual(cell?.subtitleLabel.text, "There is a newer submission for this assignment.")
        try tap(toolbarItem: 2, title: "Submit anyway")
        XCTAssertEqual(retried, true)
    }

    func test_keptHandIn_whenAssignmentDoesNotTakeThisKindOfFile_shouldNameTheKindsThatItTakes() throws {
        // WHEN the kinds are not known
        try showFailedFile(error: KeptReason.wrongKindOfFile.text)
        // THEN
        XCTAssertEqual(cell?.subtitleLabel.text, "The assignment does not take this kind of file.")

        // WHEN they are known
        controller.allowedExtensions = { ["m4a", "mp3"] }
        controller.update()
        controller.tableView.layoutIfNeeded()
        // THEN
        XCTAssertEqual(cell?.subtitleLabel.text, "The assignment takes m4a or mp3.")
        XCTAssertEqual(controller.toolbarItems?.compactMap(\.title), ["Delete"])
    }

    func test_keptHandIn_whenFileIsTooLarge_shouldNotOfferToSendIt() throws {
        try showFailedFile(error: KeptReason.tooLarge.text)

        XCTAssertEqual(cell?.subtitleLabel.text, "The file is too large.")
        XCTAssertEqual(controller.toolbarItems?.compactMap(\.title), ["Delete"])
    }

    func test_keptHandIn_whenAssignmentIsClosed_shouldNotOfferToSendIt() throws {
        try showFailedFile(error: KeptReason.closedAssignment.text)

        XCTAssertEqual(cell?.subtitleLabel.text, "This assignment takes no more submissions.")
        XCTAssertEqual(controller.toolbarItems?.compactMap(\.title), ["Delete"])
    }

    func test_missingFiles_whenNextAttemptIsFree_shouldOfferToSendAllAgain() throws {
        try showFailedFile(error: MissingFiles(arrived: 1, sent: 2, name: nil).uploadError)

        XCTAssertEqual(cell?.subtitleLabel.text, "1 of 2 files arrived. All are still here.")
        try tap(toolbarItem: 2, title: "Submit all again")
        XCTAssertEqual(retried, true)
    }

    func test_missingFiles_whenNextAttemptCounts_shouldAskFirst() throws {
        controller.nextAttempt = { .counts }
        try showFailedFile(error: MissingFiles(arrived: 1, sent: 2, name: nil).uploadError)

        // WHEN
        try tap(toolbarItem: 2, title: "Submit all again")
        // THEN
        XCTAssertEqual(retried, false)
        let alert = try XCTUnwrap(router.presented as? UIAlertController)
        XCTAssertEqual(alert.message, "It counts as a new attempt.")
        XCTAssertEqual(alert.actions.map(\.title), ["Cancel", "Submit all again"])

        // WHEN
        let action = try XCTUnwrap(alert.actions.last as? AlertAction)
        action.handler?(action)
        // THEN
        XCTAssertEqual(retried, true)
    }

    func test_missingFiles_whenItWasTheLastAttempt_shouldNotSendItAgain() throws {
        controller.nextAttempt = { .counts }
        try showFailedFile(error: MissingFiles(arrived: 1, sent: 2, name: nil).uploadError)

        // WHEN the phone hears it while the button is on the page
        controller.nextAttempt = { .notPossible }
        try tap(toolbarItem: 2, title: "Submit all again")
        // THEN
        XCTAssertEqual(retried, false)
        XCTAssertNil(router.presented)
        XCTAssertEqual(controller.toolbarItems?.compactMap(\.title), ["Delete"])
        XCTAssertEqual(cell?.subtitleLabel.text, "1 of 2 files arrived. All are still here. Write to your teacher.")
    }

    func test_missingFiles_whenThereIsNoNextAttempt_shouldLeadToTheTeacher() throws {
        controller.nextAttempt = { .notPossible }
        try showFailedFile(error: MissingFiles(arrived: 1, sent: 2, name: nil).uploadError)

        XCTAssertEqual(cell?.subtitleLabel.text, "1 of 2 files arrived. All are still here. Write to your teacher.")
        XCTAssertEqual(controller.toolbarItems?.compactMap(\.title), ["Delete"])
    }

    func test_failedFile_whenPersonTapsIt_shouldOpenAtOnce() throws {
        let file = try showFailedFile(error: "some text of the server")

        controller.tableView(controller.tableView, didSelectRowAt: IndexPath(row: 0, section: 0))

        let preview = try XCTUnwrap(router.presented as? QLPreviewController)
        XCTAssertEqual(controller.numberOfPreviewItems(in: preview), 1)
        XCTAssertEqual(controller.previewController(preview, previewItemAt: 0) as? URL, file.localFileURL)
    }

    private var cell: FilePickerCell? {
        controller.tableView.cellForRow(at: IndexPath(row: 0, section: 0)) as? FilePickerCell
    }

    private func tap(toolbarItem index: Int, title: String) throws {
        let item = try XCTUnwrap(controller.toolbarItems?[index])
        XCTAssertEqual(item.title, title)
        if let button = item.customView as? UIButton {
            button.sendActions(for: .primaryActionTriggered)
        } else {
            _ = item.target?.perform(item.action)
        }
    }

    @discardableResult
    private func showFailedFile(error: String) throws -> File {
        let url = URL.Directories.temporary.appendingPathComponent("FilePickerViewControllerTests-failed.txt")
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        let file = try UploadManager.shared.add(url: url, batchID: batchID)
        file.uploadError = error
        try UploadManager.shared.viewContext.save()
        controller.delegate = self
        controller.view.layoutIfNeeded()
        return file
    }

    // MARK: - Fault of a hand-in

    func test_showsFault_shouldBeTrueOnlyForFailedFilesOfThisAssignment() {
        let testee = FilePickerViewController
            .create(env: environment, batchID: "assignment-42", avPermissionInteractor: AVPermissionInteractorAlwaysGranted())
        testee.loadViewIfNeeded()
        let context = UploadManager.shared.viewContext
        let file: File = context.insert()
        file.filename = "some file"
        file.batchID = "assignment-42"
        file.setUser(session: currentSession)
        try? context.save()

        // WHEN the file is not sent yet
        XCTAssertEqual(testee.showsFault(ofHandInTo: "42"), false)

        // WHEN the file has failed
        file.uploadError = "some error"
        try? context.save()
        // THEN
        XCTAssertEqual(testee.showsFault(ofHandInTo: "42"), true)
        XCTAssertEqual(testee.showsFault(ofHandInTo: "7"), false)
    }
}

struct AVPermissionInteractorAlwaysGranted: AVPermissionInteractor {
    var isCameraPermitted: Bool? { true }
    var isMicrophonePermitted: Bool? { true }
    func requestCameraPermission(_ response: @escaping (Bool) -> Void) { response(true) }
    func requestMicrophonePermission(_ response: @escaping (Bool) -> Void) { response(true) }
}
