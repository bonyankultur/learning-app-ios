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

final class UnsentWorkTests: CoreTestCase {

    private let otherAccount = LoginSession.make(userID: "some other id")

    // MARK: - Uploads

    func test_exists_shouldBeTrueOnlyForWorkOfThisAccountThatIsNotSent() throws {
        // WHEN there is nothing
        XCTAssertEqual(exists(of: currentSession), false)

        // WHEN the server has the file, but nobody knows about the comment
        let comment = try makeFile(context: .submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil))
        comment.id = "some id"
        try databaseClient.save()
        // THEN
        XCTAssertEqual(exists(of: currentSession), true)

        // WHEN it is the file of an older version, whose comment has arrived
        let url = comment.localFileURL
        comment.localFileURL = nil
        try databaseClient.save()
        // THEN
        XCTAssertEqual(exists(of: currentSession), false)

        // WHEN the comment has not arrived
        comment.localFileURL = url
        comment.uploadError = "some error"
        try databaseClient.save()
        // THEN
        XCTAssertEqual(exists(of: currentSession), true)
        XCTAssertEqual(exists(of: otherAccount), false)
    }

    func test_exists_whenHandInWaits_shouldBeTrue() throws {
        // WHEN all files are uploaded, but not handed in
        let handIn = try makeFile(context: .submission(courseID: "1", assignmentID: "2", comment: nil))
        handIn.id = "some id"
        try databaseClient.save()
        // THEN
        XCTAssertEqual(exists(of: currentSession), true)

        // WHEN the files are only chosen
        handIn.context = nil
        handIn.id = nil
        handIn.batchID = "assignment-2"
        try databaseClient.save()
        // THEN
        XCTAssertEqual(exists(of: currentSession), true)

        // WHEN it is a file for a message
        handIn.batchID = "some batch"
        try databaseClient.save()
        // THEN
        XCTAssertEqual(exists(of: currentSession), false)
    }

    func test_remove_shouldDeleteFilesOfThisAccountOnly() throws {
        let handIn = try makeFile(context: .submission(courseID: "1", assignmentID: "2", comment: nil))
        let comment = try makeFile(context: .submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil))
        let otherHandIn = try makeFile(context: .submission(courseID: "1", assignmentID: "2", comment: nil), session: otherAccount)
        let urls = [handIn, comment].compactMap { $0.localFileURL }
        let otherURL = try XCTUnwrap(otherHandIn.localFileURL)

        UnsentWork.remove(of: currentSession, env: environment)

        XCTAssertEqual(urls.map { FileManager.default.fileExists(atPath: $0.path) }, [false, false])
        XCTAssertEqual(FileManager.default.fileExists(atPath: otherURL.path), true)
        XCTAssertEqual(databaseClient.fetch() as [File], [otherHandIn])
    }

    func test_childView_shouldBelongToTheLoginOfTheParent() throws {
        let childView = currentSession.childView(of: .make(id: "7"))
        _ = try makeFile(context: .submission(courseID: "1", assignmentID: "2", comment: nil), session: childView)

        // WHEN the view ends
        environment.userDidLogout(session: childView)
        // THEN
        XCTAssertEqual(exists(of: childView), true)
        XCTAssertEqual(exists(of: currentSession), true)
        XCTAssertEqual(exists(of: otherAccount), false)

        // WHEN the parent logs out
        environment.userDidLogout(session: currentSession)
        // THEN
        XCTAssertEqual(databaseClient.fetch() as [File], [])
    }

    // MARK: - Share sheet

    func test_exists_whenHandInFromTheShareSheetWaits_shouldBeTrue() throws {
        let handIn: FileSubmission = databaseClient.insert()
        handIn.courseID = "1"
        handIn.assignmentID = "2"
        handIn.assignmentName = "some name"
        handIn.files = []
        handIn.isHiddenOnDashboard = false
        handIn.isSubmitted = false
        try databaseClient.save()
        XCTAssertEqual(exists(of: currentSession), true)

        handIn.isSubmitted = true
        try databaseClient.save()
        XCTAssertEqual(exists(of: currentSession), false)
    }

    /// The logout would delete the real database, and nobody can say what waits in it.
    func test_exists_whenTheDatabaseIsOnlyInMemory_shouldBeTrue() throws {
        let session = LoginSession.make(userID: "some user of the unsent work test")
        let database = URL.Directories.databaseURL(appGroup: Bundle.main.appGroupID(), session: session)
        try makeFolder(of: database)
        defer { try? FileManager.default.removeItem(at: database.deletingLastPathComponent().deletingLastPathComponent()) }
        try "no database".write(to: database, atomically: true, encoding: .utf8)

        // WHEN
        environment.database = .create(appGroup: Bundle.main.appGroupID(), session: session, unsentWork: .shared, isExtension: true)
        environment.currentSession = session
        // THEN
        XCTAssertEqual(environment.database.isOnlyInMemory, true)
        XCTAssertEqual(exists(of: session), true)
    }

    /// The work that the person has made in the app is in the database of all accounts.
    func test_hasUnsentWork_whenTheDatabaseOfAllAccountsIsOnlyInMemory_shouldBeTrue() throws {
        let uploads = UploadManager(env: environment, identifier: "UnsentWorkTests")
        let folder = UnsentWorkFolder(
            root: workingDirectory.appendingPathComponent("UnsentWorkTests"),
            oldDatabaseFolder: workingDirectory.appendingPathComponent("UnsentWorkTests old"),
            oldUploads: workingDirectory.appendingPathComponent("UnsentWorkTests old uploads")
        )
        try makeFolder(of: folder.database)
        try "no database".write(to: folder.database, atomically: true, encoding: .utf8)
        XCTAssertEqual(uploads.hasUnsentWork(of: currentSession), false)

        environment.globalDatabase = .create(appGroup: nil, session: nil, unsentWork: folder, isExtension: true)

        XCTAssertEqual(environment.globalDatabase.isOnlyInMemory, true)
        XCTAssertEqual(uploads.hasUnsentWork(of: currentSession), true)
    }

    /// The person has heard that its files are lost, so the question would only say it again at each logout.
    func test_exists_whenTheDatabaseThatIsSetAsideIsSettled_shouldBeFalse() throws {
        let database = URL.Directories.databaseURL(appGroup: Bundle.main.appGroupID(), session: currentSession)
        let folder = database.deletingLastPathComponent().appendingPathComponent("Database.aside-42", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(exists(of: currentSession), true)

        try Data().write(to: folder.appendingPathComponent("settled"))

        XCTAssertEqual(exists(of: currentSession), false)
    }

    func test_exists_whenADatabaseIsSetAsideOrOnItsWay_shouldBeTrue() throws {
        let database = URL.Directories.databaseURL(appGroup: Bundle.main.appGroupID(), session: currentSession)
        XCTAssertEqual(exists(of: currentSession), false)

        for name in ["Database.aside-42", "Database.moving-42"] {
            let folder = database.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            XCTAssertEqual(exists(of: currentSession), true, name)
        }

        XCTAssertEqual(exists(of: currentSession), false)
    }

    // MARK: - Private helpers

    private func makeFolder(of file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    private func exists(of session: LoginSession) -> Bool {
        UnsentWork.exists(of: session, env: environment)
    }

    private func makeFile(context: FileUploadContext, session: LoginSession? = nil) throws -> File {
        let id = Foundation.UUID().uuidString
        let url = UnsentWorkFolder.shared.uploads.appendingPathComponent("\(id)/name.txt")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        let file: File = databaseClient.insert()
        file.filename = "name.txt"
        file.batchID = id
        file.localFileURL = url
        file.context = context
        file.setUser(session: session ?? currentSession)
        try databaseClient.save()
        return file
    }
}
