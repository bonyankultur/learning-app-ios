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
import TestsFoundation
import XCTest

/// Opens a database of an older version of the app as the first start after an update does. The work that waits to be sent must be there.
final class DatabaseUpdateTests: CoreTestCase {

    private static let testData = (
        date: Date.make(year: 2025, month: 9, day: 15),
        handIn: FileUploadContext.submission(courseID: "1", assignmentID: "2", comment: "some comment", attempt: 3),
        comment: FileUploadContext.submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil)
    )
    private lazy var testData = Self.testData

    private var unsentWork: UnsentWorkFolder!

    override func setUp() {
        super.setUp()
        let folder = workingDirectory.appendingPathComponent("DatabaseUpdateTests", isDirectory: true)
        unsentWork = .init(
            root: folder.appendingPathComponent("root", isDirectory: true),
            oldDatabaseFolder: folder.appendingPathComponent("caches", isDirectory: true),
            oldUploads: folder.appendingPathComponent("tmp/uploads", isDirectory: true)
        )
    }

    override func tearDown() {
        unsentWork = nil
        super.tearDown()
    }

    // MARK: - Model

    /// The versions up to 0.134 have the first model. If somebody changes it, the app does not know their databases any more.
    func test_models_shouldDifferOnlyInTheRowOfTheList() throws {
        let old = try firstModel()
        let new = NSManagedObjectModel.core

        XCTAssertEqual(old.entities.count, new.entities.count)
        let changed = new.entityVersionHashesByName.filter { old.entityVersionHashesByName[$0.key] != $0.value }.map(\.key)
        XCTAssertEqual(changed, ["InboxMessageListItem"])
        let oldFields = try XCTUnwrap(old.entitiesByName["InboxMessageListItem"]?.attributesByName.keys)
        let newFields = try XCTUnwrap(new.entitiesByName["InboxMessageListItem"]?.attributesByName.keys)
        XCTAssertEqual(Set(newFields).subtracting(oldFields), ["shownDateRaw"])
        XCTAssertEqual(Set(oldFields).subtracting(newFields), [])
    }

    // MARK: - Database of all accounts

    func test_update_shouldKeepTheWorkThatWaits() throws {
        try makeDatabase(at: unsentWork.database, model: firstModel()) { context in
            try makeWaitingFile("id 1", testData.handIn, in: context)
            try makeWaitingFile("id 2", testData.comment, in: context).id = "some id of the server"
        }

        let files = try openDatabaseOfAllAccounts { context in
            (context.fetch() as [File]).sorted { $0.filename < $1.filename }.map(WaitingFile.init)
        }

        // THEN iOS has taken the database over, and nothing had to be made again from the files
        XCTAssertEqual(asideFolders(), [])
        XCTAssertEqual(files, [
            WaitingFile(
                filename: "id 1.txt", batchID: "batch of id 1", context: testData.handIn, userID: currentSession.userID,
                serverID: nil, uploadError: "some error", size: 42, createdAt: testData.date, path: copy("id 1").path
            ),
            WaitingFile(
                filename: "id 2.txt", batchID: "batch of id 2", context: testData.comment, userID: currentSession.userID,
                serverID: "some id of the server", uploadError: "some error", size: 42, createdAt: testData.date, path: copy("id 2").path
            )
        ])
        for id in ["id 1", "id 2"] {
            XCTAssertEqual(try String(contentsOf: copy(id), encoding: .utf8), "some text of \(id)")
        }

        // WHEN the app starts once more
        let count = try openDatabaseOfAllAccounts { ($0.fetch() as [File]).count }
        // THEN
        XCTAssertEqual(count, 2)
    }

    /// As on 25 December 2026, when the model was changed two times and the app had no old one. Whatever iOS does with such a database, the
    /// work must be there after the start.
    func test_update_whenTheAppDoesNotKnowTheOldModel_shouldGetTheWorkFromTheFiles() throws {
        let unknown = try XCTUnwrap(try firstModel().copy() as? NSManagedObjectModel)
        let field = NSAttributeDescription()
        field.name = "someFieldThatWentAway"
        field.attributeType = .stringAttributeType
        field.isOptional = true
        unknown.entitiesByName["Course"]?.properties.append(field)
        try makeDatabase(at: unsentWork.database, model: unknown) { context in
            unsentWork.saveRecord(of: try makeWaitingFile("id 1", testData.handIn, in: context))
        }

        let files = try openDatabaseOfAllAccounts { context in (context.fetch() as [File]).map(WaitingFile.init) }

        print("\nDATABASE WITH A MODEL THAT THE APP DOES NOT KNOW: \(asideFolders().isEmpty ? "iOS takes it over" : "iOS does not open it")")
        XCTAssertEqual(files.map(\.filename), ["id 1.txt"])
        XCTAssertEqual(files.first?.context, testData.handIn)
        XCTAssertEqual(files.first?.userID, currentSession.userID)
        XCTAssertEqual(files.first?.path, copy("id 1").path)
    }

    // MARK: - Database of one account

    /// The files that the person has shared from another app wait here, and there is no second record of them.
    func test_update_shouldKeepTheHandInOfTheShareSheetAndTheList() throws {
        let session = LoginSession.make(userID: "some user of the update test")
        let database = URL.Directories.databaseURL(appGroup: nil, session: session)
        let folder = URL.Directories.documents.appendingPathComponent(session.uniqueID, isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        try makeDatabase(at: database, model: firstModel()) { context in
            let submission: FileSubmission = context.insert()
            submission.courseID = "1"
            submission.assignmentID = "2"
            submission.comment = "some comment"
            submission.submissionError = "some error"
            let item: FileUploadItem = context.insert()
            item.localFileURL = URL(fileURLWithPath: "/some/folder/some file.txt")
            item.apiID = "some id of the server"
            item.fileSize = 42
            item.fileSubmission = submission
            let row: InboxMessageListItem = context.insert()
            row.messageId = "7"
            row.message = "some text"
            row.dateRaw = testData.date
        }

        let container = NSPersistentContainer.create(appGroup: nil, session: session)
        defer { close(container) }
        let submissions: [FileSubmission] = container.viewContext.fetch()
        let rows: [InboxMessageListItem] = container.viewContext.fetch()

        XCTAssertEqual(submissions.map(\.assignmentID), ["2"])
        XCTAssertEqual(submissions.first?.comment, "some comment")
        XCTAssertEqual(submissions.first?.submissionError, "some error")
        let item = try XCTUnwrap(submissions.first?.files.first)
        XCTAssertEqual(submissions.first?.files.count, 1)
        XCTAssertEqual(item.localFileURL.path, "/some/folder/some file.txt")
        XCTAssertEqual(item.apiID, "some id of the server")
        XCTAssertEqual(item.fileSize, 42)
        // A row of the older version shows its old date until the list loads
        XCTAssertEqual(rows.map(\.messageId), ["7"])
        XCTAssertEqual(rows.first?.shownDateRaw, nil)
        XCTAssertEqual(rows.first?.date, testData.date.relativeDateOnlyString)
    }

    // MARK: - Private helpers

    /// The values, because the database is closed before the test looks at them.
    fileprivate struct WaitingFile: Equatable {
        let filename: String
        let batchID: String?
        let context: FileUploadContext?
        let userID: String?
        let serverID: String?
        let uploadError: String?
        let size: Int
        let createdAt: Date?
        let path: String?
    }

    private func firstModel() throws -> NSManagedObjectModel {
        NSPersistentContainer.registerCoreTransformers()
        let models = try XCTUnwrap(Bundle.core.url(forResource: "Database", withExtension: "momd"))
        return try XCTUnwrap(NSManagedObjectModel(contentsOf: models.appendingPathComponent("Database.mom")))
    }

    private func makeDatabase(at url: URL, model: NSManagedObjectModel, fill: (NSManagedObjectContext) throws -> Void) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let container = NSPersistentContainer(name: "Database", managedObjectModel: model)
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: url)]
        container.loadPersistentStores { XCTAssertNil($1) }
        try fill(container.viewContext)
        try container.viewContext.save()
        close(container)
    }

    /// The same way as at each start of the app.
    private func openDatabaseOfAllAccounts<T>(_ read: (NSManagedObjectContext) -> T) throws -> T {
        let container = NSPersistentContainer.create(appGroup: nil, session: nil, unsentWork: unsentWork)
        defer { close(container) }
        // Not the empty one in the memory
        XCTAssertEqual(container.persistentStoreCoordinator.persistentStores.map(\.url?.lastPathComponent), ["Database.sqlite"])
        return read(container.viewContext)
    }

    private func close(_ container: NSPersistentContainer) {
        container.viewContext.reset()
        let coordinator = container.persistentStoreCoordinator
        coordinator.persistentStores.forEach { try? coordinator.remove($0) }
    }

    @discardableResult
    private func makeWaitingFile(_ id: String, _ uploadContext: FileUploadContext, in context: NSManagedObjectContext) throws -> File {
        let copy = copy(id)
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "some text of \(id)".write(to: copy, atomically: true, encoding: .utf8)
        let file: File = context.insert()
        file.filename = "\(id).txt"
        file.batchID = "batch of \(id)"
        file.localFileURL = copy
        file.context = uploadContext
        file.setUser(session: currentSession)
        file.uploadError = "some error"
        file.size = 42
        file.createdAt = testData.date
        return file
    }

    private func copy(_ id: String) -> URL {
        unsentWork.uploads.appendingPathComponent("\(id)/name.txt", isDirectory: false)
    }

    private func asideFolders() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: unsentWork.root.path)) ?? []
        return names.filter { $0.hasPrefix("Database.aside-") }
    }
}

private extension DatabaseUpdateTests.WaitingFile {
    init(_ file: File) {
        self.init(
            filename: file.filename,
            batchID: file.batchID,
            context: file.context,
            userID: file.userID,
            serverID: file.id,
            uploadError: file.uploadError,
            size: file.size,
            createdAt: file.createdAt,
            path: file.localFileURL?.path
        )
    }
}
