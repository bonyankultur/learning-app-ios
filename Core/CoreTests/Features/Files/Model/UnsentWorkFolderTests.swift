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
import CoreData
import XCTest

final class UnsentWorkFolderTests: CoreTestCase {

    private static let databaseParts = ["Database.sqlite", "Database.sqlite-wal", "Database.sqlite-shm", ".Database_SUPPORT"]
    private lazy var databaseParts = Self.databaseParts

    private var testee: UnsentWorkFolder!
    private var folder: URL { workingDirectory.appendingPathComponent("UnsentWorkFolderTests", isDirectory: true) }

    override func setUp() {
        super.setUp()
        testee = .init(
            root: folder.appendingPathComponent("root", isDirectory: true),
            oldDatabaseFolder: folder.appendingPathComponent("caches", isDirectory: true),
            oldUploads: folder.appendingPathComponent("tmp/uploads", isDirectory: true)
        )
        try? FileManager.default.createDirectory(at: testee.oldDatabaseFolder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    // MARK: - Database

    func test_prepareDatabase_shouldMoveAllPartsOnce() throws {
        try databaseParts.forEach { try write($0, to: testee.oldDatabaseFolder.appendingPathComponent($0)) }

        // WHEN
        var url = testee.prepareDatabase()
        // THEN
        XCTAssertEqual(url, testee.database)
        for part in databaseParts {
            XCTAssertEqual(text(at: newPart(part)), part)
            XCTAssertEqual(exists(testee.oldDatabaseFolder.appendingPathComponent(part)), false)
        }

        // WHEN it is there already
        try write("some other database", to: testee.oldDatabaseFolder.appendingPathComponent(databaseParts[0]))
        url = testee.prepareDatabase()
        // THEN
        XCTAssertEqual(url, testee.database)
        XCTAssertEqual(text(at: testee.database), databaseParts[0])
    }

    func test_prepareDatabase_whenAppEndedInTheMiddle_shouldGoOn() throws {
        let movingFolder = testee.root.appendingPathComponent("Database.moving", isDirectory: true)
        try write(databaseParts[0], to: movingFolder.appendingPathComponent(databaseParts[0]))
        try write(databaseParts[1], to: testee.oldDatabaseFolder.appendingPathComponent(databaseParts[1]))

        let url = testee.prepareDatabase()

        XCTAssertEqual(url, testee.database)
        XCTAssertEqual(text(at: newPart(databaseParts[0])), databaseParts[0])
        XCTAssertEqual(text(at: newPart(databaseParts[1])), databaseParts[1])
        XCTAssertEqual(exists(movingFolder), false)
    }

    func test_prepareDatabase_whenFolderCanNotBeMade_shouldKeepTheOldPlace() throws {
        let oldDatabase = testee.oldDatabaseFolder.appendingPathComponent(databaseParts[0])
        try write("some database", to: oldDatabase)
        // A file with the name of the folder
        try write("", to: testee.root)

        XCTAssertEqual(testee.prepareDatabase(), oldDatabase)
        XCTAssertEqual(text(at: oldDatabase), "some database")
    }

    func test_prepareDatabase_whenThereIsNoOldOne_shouldMakeTheFolder() {
        XCTAssertEqual(testee.prepareDatabase(), testee.database)
        XCTAssertEqual(exists(testee.database.deletingLastPathComponent()), true)
    }

    func test_setAsideDatabase_shouldKeepAllPartsAndTheFiles() throws {
        for part in databaseParts {
            try write(part, to: newPart(part))
        }
        let file = testee.uploads.appendingPathComponent("id 1/name.txt")
        try write("some text", to: file)
        Clock.mockNow(Date().addingTimeInterval(20 * 24 * 60 * 60))

        // WHEN
        let isSetAside = testee.setAsideDatabase(at: testee.database)
        testee.removeLostFiles(in: databaseClient)
        // THEN
        XCTAssertEqual(isSetAside, true)
        XCTAssertEqual(exists(testee.database), false)
        XCTAssertEqual(exists(file), true)
        let folders = try FileManager.default.contentsOfDirectory(at: testee.root, includingPropertiesForKeys: nil)
        let asideFolder = try XCTUnwrap(folders.first { $0.lastPathComponent.hasPrefix("Database.aside-") })
        XCTAssertEqual(databaseParts.map { text(at: asideFolder.appendingPathComponent($0)) }, databaseParts)

        // WHEN nobody has needed it for a long time
        Clock.mockNow(Date().addingTimeInterval(31 * 24 * 60 * 60))
        testee.removeLostFiles(in: databaseClient)
        // THEN
        XCTAssertEqual(exists(asideFolder), false)
        XCTAssertEqual(exists(file), false)
    }

    func test_takeBackWork_whenDatabaseOpensLater_shouldBringTheWorkBack() throws {
        let handIn = FileUploadContext.submission(courseID: "1", assignmentID: "2", comment: nil, attempt: 3)
        LoginSession.add(currentSession)
        try makeDatabase(files: [("id 1", handIn, currentSession), ("id 2", handIn, currentSession), ("id 3", handIn, .make(userID: "some other id"))])
        try write("some text", to: testee.oldUploads.appendingPathComponent("id 1/name.txt"))
        try write("some text", to: testee.oldUploads.appendingPathComponent("id 3/name.txt"))
        XCTAssertEqual(testee.setAsideDatabase(at: testee.database), true)
        let asideFolder = try XCTUnwrap(asideFolders().first)
        let database = asideFolder.appendingPathComponent(databaseParts[0])
        let content = try Data(contentsOf: database)

        // WHEN it still does not open
        try write("no database", to: database)
        testee.takeBackWork(in: databaseClient)
        // THEN nothing is lost, and the file is in a place that the system does not empty
        XCTAssertEqual(databaseClient.fetch() as [File], [])
        XCTAssertEqual(asideFolders().count, 1)
        XCTAssertEqual(text(at: testee.uploads.appendingPathComponent("id 1/name.txt")), "some text")

        // WHEN it opens at a later start
        try content.write(to: database)
        testee.takeBackWork(in: databaseClient)
        testee.takeBackWork(in: databaseClient)
        // THEN the work is back, but not the one whose copy is gone and not the one whose account has logged out
        let files: [File] = databaseClient.fetch()
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(files.first?.localFileURL?.path, testee.uploads.appendingPathComponent("id 1/name.txt").path)
        XCTAssertEqual(files.first?.context, handIn)
        XCTAssertEqual(files.first?.batchID, "assignment-2")
        XCTAssertEqual(files.first?.userID, currentSession.userID)
        XCTAssertNotNil(files.first?.uploadError)
        XCTAssertEqual(asideFolders(), [])
        // An account can be missing without a logout, so its file waits thirty days.
        XCTAssertEqual(text(at: testee.uploads.appendingPathComponent("id 3/name.txt")), "some text")
    }

    func test_takeBackWork_whenOnlyTheCommentIsMissingOnTheServer_shouldBringItBack() throws {
        let comment = FileUploadContext.submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil)
        LoginSession.add(currentSession)
        try makeDatabase(files: [("id 1", comment, currentSession), ("id 2", comment, currentSession)]) { file in
            file.id = "some id"
            // The other one has arrived.
            file.uploadError = file.localFileURL?.path.contains("id 1") == true ? "some error" : nil
        }
        XCTAssertEqual(testee.setAsideDatabase(at: testee.database), true)

        testee.takeBackWork(in: databaseClient)

        let files: [File] = databaseClient.fetch()
        XCTAssertEqual(files.map(\.uploadError), ["some error"])
        XCTAssertEqual(files.first?.id, "some id")
        XCTAssertEqual(files.first?.localFileURL?.path, testee.uploads.appendingPathComponent("id 1/name.txt").path)
        XCTAssertEqual(asideFolders(), [])
    }

    func test_takeBackWork_whenFileCanNotMove_shouldKeepTheOldDatabase() throws {
        let handIn = FileUploadContext.submission(courseID: "1", assignmentID: "2", comment: nil, attempt: 3)
        LoginSession.add(currentSession)
        try makeDatabase(files: [("id 1", handIn, currentSession)]) { file in
            // The folder of the app had another path then.
            file.localFileURL = URL(fileURLWithPath: "/some/other/app/tmp/uploads/id 1/name.txt")
        }
        try write("some text", to: testee.oldUploads.appendingPathComponent("id 1/name.txt"))
        XCTAssertEqual(testee.setAsideDatabase(at: testee.database), true)

        // WHEN a file has the name of the folder
        try write("", to: testee.uploads)
        testee.takeBackWork(in: databaseClient)
        // THEN
        XCTAssertEqual(databaseClient.fetch() as [File], [])
        XCTAssertEqual(asideFolders().count, 1)

        // WHEN
        try FileManager.default.removeItem(at: testee.uploads)
        testee.takeBackWork(in: databaseClient)
        // THEN
        XCTAssertEqual((databaseClient.fetch() as [File]).count, 1)
        XCTAssertEqual(asideFolders(), [])
    }

    func test_takeBackWork_whenAnotherFileCanNotMove_shouldWaitWithTheCommentWithoutCopy() throws {
        let comment = FileUploadContext.submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil)
        LoginSession.add(currentSession)
        try makeDatabase(files: [("id 1", comment, currentSession), ("id 2", comment, currentSession)]) { file in
            let isUploaded = file.localFileURL?.path.contains("id 1") == true
            // The folder of the app had another path then. Else the record could use the file in its old place.
            file.localFileURL = URL(fileURLWithPath: "/some/other/app/tmp/uploads/\(isUploaded ? "id 1" : "id 2")/name.txt")
            guard isUploaded else { return }
            file.id = "some id"
            file.uploadError = "some error"
        }
        try write("some text", to: testee.oldUploads.appendingPathComponent("id 2/name.txt"))
        XCTAssertEqual(testee.setAsideDatabase(at: testee.database), true)

        // WHEN a file has the name of the folder
        try write("", to: testee.uploads)
        testee.takeBackWork(in: databaseClient)
        // THEN
        XCTAssertEqual(databaseClient.fetch() as [File], [])

        // WHEN
        try FileManager.default.removeItem(at: testee.uploads)
        testee.takeBackWork(in: databaseClient)
        // THEN
        XCTAssertEqual((databaseClient.fetch() as [File]).count, 2)
        XCTAssertEqual(asideFolders(), [])
    }

    func test_takeBackWork_whenTriesHaveEndedTheApp_shouldStopAfterTheSecondOne() throws {
        let handIn = FileUploadContext.submission(courseID: "1", assignmentID: "2", comment: nil, attempt: 3)
        LoginSession.add(currentSession)
        try makeDatabase(files: [("id 1", handIn, currentSession)])
        try write("some text", to: testee.oldUploads.appendingPathComponent("id 1/name.txt"))
        XCTAssertEqual(testee.setAsideDatabase(at: testee.database), true)
        let folder = try XCTUnwrap(asideFolders().first)
        try write("", to: folder.appendingPathComponent("trying"))
        try write("", to: folder.appendingPathComponent("trying again"))

        // WHEN two tries have ended the app
        testee.takeBackWork(in: databaseClient)
        // THEN
        XCTAssertEqual(databaseClient.fetch() as [File], [])
        XCTAssertEqual(asideFolders().count, 1)

        // WHEN it was only one
        try FileManager.default.removeItem(at: folder.appendingPathComponent("trying again"))
        testee.takeBackWork(in: databaseClient)
        // THEN
        XCTAssertEqual((databaseClient.fetch() as [File]).count, 1)
        XCTAssertEqual(asideFolders(), [])
    }

    func test_takeBackWork_whenPersonHasLoggedOutAndInAgain_shouldNotBringTheWorkBack() throws {
        let handIn = FileUploadContext.submission(courseID: "1", assignmentID: "2", comment: nil, attempt: 3)
        let otherAccount = LoginSession.make(userID: "some other id")
        LoginSession.add(currentSession)
        LoginSession.add(otherAccount)
        try makeDatabase(files: [
            ("id 1", handIn, currentSession),
            ("id 2", handIn, currentSession.childView(of: .make(id: "7"))),
            ("id 3", handIn, otherAccount)
        ])
        for id in 1...3 {
            try write("some text", to: testee.oldUploads.appendingPathComponent("id \(id)/name.txt"))
        }
        XCTAssertEqual(testee.setAsideDatabase(at: testee.database), true)

        testee.rememberLogout(of: currentSession)
        testee.takeBackWork(in: databaseClient)

        XCTAssertEqual((databaseClient.fetch() as [File]).map(\.userID), [otherAccount.userID])
        XCTAssertEqual(asideFolders(), [])
        // also not their files
        let copies = (1...3).map { exists(testee.uploads.appendingPathComponent("id \($0)/name.txt")) }
        XCTAssertEqual(copies, [false, false, true])
    }

    func test_takeBackWork_whenRecordIsThereAlready_shouldNotMakeItTwice() throws {
        let handIn = FileUploadContext.submission(courseID: "1", assignmentID: "2", comment: nil, attempt: 3)
        LoginSession.add(currentSession)
        try makeDatabase(files: [("id 1", handIn, currentSession)])
        XCTAssertEqual(testee.setAsideDatabase(at: testee.database), true)
        let file = try makeWaitingFile(id: "id 1") { $0.context = handIn }

        testee.takeBackWork(in: databaseClient)

        XCTAssertEqual(databaseClient.fetch() as [File], [file])
        XCTAssertEqual(asideFolders(), [])
    }

    // MARK: - Files from before

    func test_moveOldUploads_shouldMoveFileAndRecord() throws {
        let oldURL = testee.oldUploads.appendingPathComponent("id 1/name 1.txt")
        try write("some text", to: oldURL)
        let file = makeFile(url: oldURL)

        testee.moveOldUploads(in: databaseClient)

        XCTAssertEqual(file.localFileURL, testee.uploads.appendingPathComponent("id 1/name 1.txt"))
        XCTAssertEqual(file.localFileURL.flatMap(text), "some text")
        XCTAssertEqual(exists(oldURL), false)
        XCTAssertEqual(databaseClient.hasChanges, false)
    }

    func test_moveOldUploads_shouldSaveThePersonInTheNewForm() throws {
        let file = makeFile(url: testee.oldUploads.appendingPathComponent("id 1/name 1.txt"))
        let user = File.User(session: currentSession)
        let oldForm = Data(#"{ "id": "\#(user.id)", "baseURL": "\#(user.baseURL.absoluteString)" }"#.utf8)
        file.userRaw = oldForm
        let fileWithoutCopy = makeFile(url: testee.oldUploads.appendingPathComponent("id 2/name 2.txt"))
        fileWithoutCopy.localFileURL = nil
        fileWithoutCopy.userRaw = oldForm
        try databaseClient.save()

        testee.moveOldUploads(in: databaseClient)

        XCTAssertEqual(file.userRaw, user.savedForm)
        XCTAssertEqual(fileWithoutCopy.userRaw, user.savedForm)
    }

    func test_moveOldUploads_whenAppEndedBeforeTheRecordChanged_shouldFindTheFile() throws {
        let newURL = testee.uploads.appendingPathComponent("id 1/name 1.txt")
        try write("some text", to: newURL)
        let file = makeFile(url: testee.oldUploads.appendingPathComponent("id 1/name 1.txt"))

        testee.moveOldUploads(in: databaseClient)

        XCTAssertEqual(file.localFileURL, newURL)
        XCTAssertEqual(text(at: newURL), "some text")
    }

    func test_moveOldUploads_whenFolderOfTheAppHasChanged_shouldFindTheFile() throws {
        try write("some text", to: testee.oldUploads.appendingPathComponent("id 1/name 1.txt"))
        let file = makeFile(url: URL(fileURLWithPath: "/some/folder/before/the/update/tmp/uploads/id 1/name 1.txt"))

        testee.moveOldUploads(in: databaseClient)

        XCTAssertEqual(file.localFileURL.flatMap(text), "some text")
    }

    func test_moveOldUploads_whenFileIsGoneOrFromAnotherPlace_shouldChangeNothing() throws {
        let otherURL = folder.appendingPathComponent("some other folder/name 1.txt")
        try write("some text", to: otherURL)
        let otherFile = makeFile(url: otherURL)
        let lostURL = testee.oldUploads.appendingPathComponent("id 2/name 2.txt")
        let lostFile = makeFile(url: lostURL)

        testee.moveOldUploads(in: databaseClient)

        XCTAssertEqual(otherFile.localFileURL, otherURL)
        XCTAssertEqual(text(at: otherURL), "some text")
        XCTAssertEqual(lostFile.localFileURL, lostURL)
    }

    // MARK: - Copies

    func test_add_shouldMakeCopyThatIsNotInTheBackup() throws {
        let url = folder.appendingPathComponent("name 1.txt")
        try write("some text", to: url)

        // WHEN
        let copy = try testee.add(url)
        // THEN
        XCTAssertEqual(text(at: copy), "some text")
        XCTAssertEqual(text(at: url), "some text")
        XCTAssertEqual(copy.path.hasPrefix(testee.uploads.path + "/"), true)
        XCTAssertEqual(try testee.root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)

        // WHEN a path has no folder of its own
        try? testee.remove(testee.uploads.appendingPathComponent("not there.txt"))
        // THEN
        XCTAssertEqual(text(at: copy), "some text")

        // WHEN
        try testee.remove(copy)
        // THEN
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: testee.uploads.path), [])
    }

    func test_add_whenCopyFails_shouldThrowAndLeaveNothing() throws {
        XCTAssertThrowsError(try testee.add(folder.appendingPathComponent("not there.txt")))

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: testee.uploads.path), [])
    }

    func test_removeLostFiles_shouldKeepOnlyWhatSomebodyCanStillSend() throws {
        let handIn = try makeWaitingFile(id: "id 1") { $0.context = .submission(courseID: "1", assignmentID: "2", comment: nil) }
        let comment = try makeWaitingFile(id: "id 2") {
            $0.context = .submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil)
        }
        let chosenFile = try makeWaitingFile(id: "id 3") { $0.batchID = "assignment-2" }
        let runningUpload = try makeWaitingFile(id: "id 4") {
            $0.context = .myFiles
            $0.taskID = "some task"
        }
        _ = try makeWaitingFile(id: "id 5") { $0.context = .myFiles }
        try write("no record", to: testee.uploads.appendingPathComponent("id 6/name.txt"))

        // WHEN
        testee.removeLostFiles(in: databaseClient)
        // THEN
        var folders = try FileManager.default.contentsOfDirectory(atPath: testee.uploads.path)
        XCTAssertEqual(Set(folders), ["id 1", "id 2", "id 3", "id 4", "id 6"])
        XCTAssertEqual(Set(databaseClient.fetch() as [File]), [handIn, comment, chosenFile, runningUpload])

        // WHEN a file has been without a record for a long time
        Clock.mockNow(Date().addingTimeInterval(31 * 24 * 60 * 60))
        testee.removeLostFiles(in: databaseClient)
        // THEN
        folders = try FileManager.default.contentsOfDirectory(atPath: testee.uploads.path)
        XCTAssertEqual(Set(folders), ["id 1", "id 2", "id 3", "id 4"])
    }

    func test_markInterruptedWork_shouldTellOnlyWhereNothingRunsAndNothingHasFailed() throws {
        let comment = FileUploadContext.submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil)
        let interrupted = try makeWaitingFile(id: "id 1") { $0.context = comment }
        let running = try makeWaitingFile(id: "id 2") {
            $0.context = comment
            $0.batchID = "some other batch"
            $0.taskID = "some task"
        }
        let uploaded = try makeWaitingFile(id: "id 3") {
            $0.context = comment
            $0.id = "some id"
        }
        let uploadedWithoutAnswer = try makeWaitingFile(id: "id 8") {
            $0.context = comment
            $0.id = "some id"
        }
        testee.saveRecord(of: uploadedWithoutAnswer)
        let failed = try makeWaitingFile(id: "id 4") {
            $0.context = comment
            $0.uploadError = "some error"
        }
        let onlyChosen = try makeWaitingFile(id: "id 5") { $0.batchID = "assignment-2" }
        let handInWithoutAddress = try makeWaitingFile(id: "id 6") {
            $0.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
            $0.taskID = UploadManager.handInTaskID
        }
        let handInWithoutAnswer = try makeWaitingFile(id: "id 7") {
            $0.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
            $0.taskID = UploadManager.handInTaskID
            $0.id = "some id"
        }

        testee.markInterruptedWork(in: databaseClient)

        XCTAssertEqual(interrupted.uploadError, "There was an unexpected error. Please try again.")
        XCTAssertEqual(handInWithoutAddress.uploadError, "There was an unexpected error. Please try again.")
        XCTAssertEqual(handInWithoutAddress.isUploading, false)
        XCTAssertEqual(handInWithoutAnswer.uploadError, "There was an unexpected error. Please try again.")
        XCTAssertEqual(handInWithoutAnswer.isUploading, false)
        XCTAssertEqual(handInWithoutAnswer.id, "some id")
        XCTAssertEqual(running.uploadError, nil)
        XCTAssertEqual(uploaded.uploadError, nil)
        XCTAssertEqual(uploadedWithoutAnswer.uploadError, "There was an unexpected error. Please try again.")
        XCTAssertEqual(uploadedWithoutAnswer.id, "some id")
        XCTAssertEqual(failed.uploadError, "some error")
        XCTAssertEqual(onlyChosen.uploadError, nil)
    }

    func test_markInterruptedWork_whenSystemStillUploadsAnotherFileOfTheComment_shouldWait() throws {
        let comment = FileUploadContext.submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil)
        let uploaded = try makeWaitingFile(id: "id 1") {
            $0.context = comment
            $0.id = "some id"
        }
        testee.saveRecord(of: uploaded)
        let withoutAddress = try makeWaitingFile(id: "id 2") { $0.context = comment }
        let running = try makeWaitingFile(id: "id 3") {
            $0.context = comment
            $0.taskID = "some task"
        }
        let files = [uploaded, withoutAddress, running]

        // WHEN the app starts during the upload
        testee.markInterruptedWork(in: databaseClient)
        // THEN
        XCTAssertEqual(files.map(\.uploadError), [nil, nil, nil])
        XCTAssertEqual(running.taskID, "some task")

        // WHEN it starts after it
        running.taskID = nil
        running.id = "some other id"
        testee.saveRecord(of: running)
        try databaseClient.save()
        testee.markInterruptedWork(in: databaseClient)
        // THEN
        XCTAssertEqual(files.contains { $0.uploadError == nil }, false)
    }

    func test_isLocked_whenDatabaseCanNotBeRead_shouldBeTrue() throws {
        XCTAssertEqual(testee.isLocked, false)

        // WHEN
        try write("some database", to: testee.database)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: testee.database.path)
        // THEN
        XCTAssertEqual(testee.isLocked, true)
    }

    // MARK: - Records beside the files

    func test_restoreLostRecords_whenDatabaseIsNew_shouldMakeThemAgain() throws {
        let date = Date.make(year: 2025, month: 9, day: 15)
        let context = FileUploadContext.submission(courseID: "1", assignmentID: "2", comment: "some comment", attempt: 3)
        let handIn = try makeWaitingFile(id: "id 1") {
            $0.context = context
            $0.batchID = "assignment-2"
            $0.createdAt = date
            $0.size = 42
            $0.setUser(session: currentSession)
        }
        let copy = try XCTUnwrap(handIn.localFileURL)
        testee.saveRecord(of: handIn)

        // WHEN the database still has the record
        testee.restoreLostRecords(in: databaseClient)
        // THEN
        XCTAssertEqual((databaseClient.fetch() as [File]).count, 1)

        // WHEN it is empty
        databaseClient.delete(handIn)
        try databaseClient.save()
        testee.restoreLostRecords(in: databaseClient)
        testee.removeLostFiles(in: databaseClient)
        // THEN
        let files: [File] = databaseClient.fetch()
        XCTAssertEqual(files.count, 1)
        let file = try XCTUnwrap(files.first)
        XCTAssertEqual(file.context, context)
        XCTAssertEqual(file.batchID, "assignment-2")
        XCTAssertEqual(file.createdAt, date)
        XCTAssertEqual(file.size, 42)
        XCTAssertEqual(file.filename, "name.txt")
        XCTAssertEqual(file.userID, currentSession.userID)
        XCTAssertEqual(file.localFileURL, copy)
        XCTAssertEqual(text(at: copy), "some text")
        XCTAssertNotNil(file.uploadError)
    }

    func test_saveRecord_whenFileIsDeleted_shouldForgetIt() throws {
        let handIn = try makeWaitingFile(id: "id 1") { $0.context = .submission(courseID: "1", assignmentID: "2", comment: nil) }
        testee.saveRecord(of: handIn)

        databaseClient.delete(handIn)
        testee.saveRecord(of: handIn)
        try databaseClient.save()
        testee.restoreLostRecords(in: databaseClient)

        XCTAssertEqual(databaseClient.fetch() as [File], [])
    }

    func test_restoreLostRecords_whenCopyIsGone_shouldNotMakeIt() throws {
        let handIn = try makeWaitingFile(id: "id 1") { $0.context = .submission(courseID: "1", assignmentID: "2", comment: nil) }
        testee.saveRecord(of: handIn)
        try testee.remove(XCTUnwrap(handIn.localFileURL))
        databaseClient.delete(handIn)
        try databaseClient.save()

        testee.restoreLostRecords(in: databaseClient)

        XCTAssertEqual(databaseClient.fetch() as [File], [])
    }

    // MARK: - Remove all

    func test_removeAll_whenAnotherDatabaseIsOpen_shouldAlsoRemoveTheFileOfTheDatabase() throws {
        try write("some database", to: testee.database)
        try write("some work", to: testee.uploads.appendingPathComponent("id 1/name 1.txt"))
        _ = makeFile(url: testee.uploads.appendingPathComponent("id 1/name 1.txt"))

        testee.removeAll(in: database)

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: testee.root.path), [])
        XCTAssertEqual(databaseClient.fetch() as [File], [])
    }

    // MARK: - Address in the database

    func test_savedAddress_whenFolderOfTheAppChanges_shouldLeadToTheNewOne() throws {
        let path = "id 1/åäö name 100%.txt"
        let otherFolder = UnsentWorkFolder(
            root: URL(fileURLWithPath: "/some/other/root"),
            oldDatabaseFolder: testee.oldDatabaseFolder,
            oldUploads: testee.oldUploads
        )

        let savedURL = try XCTUnwrap(testee.saved(testee.uploads.appendingPathComponent(path)))

        XCTAssertEqual(savedURL.absoluteString.contains("root"), false)
        XCTAssertEqual(testee.resolved(savedURL)?.path, testee.uploads.path + "/" + path)
        XCTAssertEqual(otherFolder.resolved(savedURL)?.path, "/some/other/root/uploads/" + path)
    }

    func test_savedAddress_whenFileIsInAnotherPlace_shouldStay() {
        let url = URL(fileURLWithPath: "/some/file.txt")

        XCTAssertEqual(testee.saved(url), url)
        XCTAssertEqual(testee.resolved(url), url)
        XCTAssertEqual(testee.saved(nil), nil)
        XCTAssertEqual(testee.resolved(nil), nil)
    }

    func test_file_shouldNotSaveTheFolderOfTheApp() throws {
        let url = UnsentWorkFolder.shared.uploads.appendingPathComponent("id 1/name 1.txt", isDirectory: false)
        let file = makeFile(url: url)

        let savedURL = try XCTUnwrap(file.primitiveValue(forKey: #keyPath(File.localFileURL)) as? URL)
        XCTAssertEqual(savedURL.absoluteString, "unsent-work:/id%201/name%201.txt")
        XCTAssertEqual(file.localFileURL, url)
    }

    // MARK: - Private helpers

    /// A real database with files in the old place, closed again.
    private func makeDatabase(
        files: [(id: String, context: FileUploadContext, session: LoginSession)],
        change: (File) -> Void = { _ in }
    ) throws {
        try FileManager.default.createDirectory(at: testee.database.deletingLastPathComponent(), withIntermediateDirectories: true)
        let container = NSPersistentContainer(name: "Database", managedObjectModel: .core)
        let description = NSPersistentStoreDescription(url: testee.database)
        // All in one file, so that the test can break it and repair it.
        description.setOption(["journal_mode": "DELETE"] as NSDictionary, forKey: NSSQLitePragmasOption)
        container.persistentStoreDescriptions = [description]
        container.loadPersistentStores { XCTAssertNil($1) }
        for (id, context, session) in files {
            let file: File = container.viewContext.insert()
            file.filename = "name.txt"
            file.batchID = "assignment-2"
            file.localFileURL = testee.oldUploads.appendingPathComponent("\(id)/name.txt")
            file.context = context
            file.setUser(session: session)
            change(file)
        }
        try container.viewContext.save()
        let coordinator = container.persistentStoreCoordinator
        try coordinator.persistentStores.forEach { try coordinator.remove($0) }
    }

    private func asideFolders() -> [URL] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: testee.root, includingPropertiesForKeys: nil)) ?? []
        return folders.filter { $0.lastPathComponent.hasPrefix("Database.aside-") }
    }

    private func makeFile(url: URL) -> File {
        let file: File = databaseClient.insert()
        file.filename = url.lastPathComponent
        file.batchID = "some batch"
        file.localFileURL = url
        try? databaseClient.save()
        return file
    }

    private func makeWaitingFile(id: String, change: (File) -> Void) throws -> File {
        let url = testee.uploads.appendingPathComponent("\(id)/name.txt")
        try write("some text", to: url)
        let file = makeFile(url: url)
        change(file)
        try databaseClient.save()
        return file
    }

    private func newPart(_ name: String) -> URL {
        testee.database.deletingLastPathComponent().appendingPathComponent(name)
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func text(at url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}
