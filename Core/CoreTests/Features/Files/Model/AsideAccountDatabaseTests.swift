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

import Combine
@testable import Core
import CoreData
import TestsFoundation
import XCTest

final class AsideAccountDatabaseTests: CoreTestCase {

    private static let testData = (
        broken: "no database",
        date: Date.make(year: 2025, month: 9, day: 15),
        day: 24 * 60 * 60 as TimeInterval
    )
    private lazy var testData = Self.testData

    private var testee: AsideAccountDatabase!
    private var foundHandIns: [String]!
    private var lostFileCount = 0
    private var subscriptions = Set<AnyCancellable>()

    private let session = LoginSession.make(userID: "some user of the aside test")
    private var accountFolder: URL { URL.Directories.documents.appendingPathComponent(session.uniqueID, isDirectory: true) }
    private var database: URL { URL.Directories.databaseURL(appGroup: nil, session: session) }
    private var asideFolder: URL { database.deletingLastPathComponent().appendingPathComponent("Database.aside", isDirectory: true) }
    private var asideDatabase: URL { asideFolder.appendingPathComponent("Database.sqlite") }

    override func setUp() {
        super.setUp()
        try? FileManager.default.removeItem(at: accountFolder)
        testee = .init(database: database)
        foundHandIns = []
        lostFileCount = 0
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: accountFolder)
        Clock.reset()
        subscriptions.removeAll()
        testee = nil
        foundHandIns = nil
        super.tearDown()
    }

    // MARK: - Start of the app

    func test_create_whenTheDatabaseIsBroken_shouldSetItAsideAndStartWithANewOne() throws {
        try write(testData.broken, to: database)

        // WHEN
        try open()
        // THEN
        XCTAssertEqual(text(at: asideDatabase), testData.broken)

        // WHEN the app starts again
        try open()
        // THEN the old one stays, because it still does not open
        XCTAssertEqual(text(at: asideDatabase), testData.broken)
    }

    func test_create_whenItBreaksAtEachStart_shouldKeepOnlyTheFirstOne() throws {
        try write("the first one", to: database)
        try open()

        for number in 2...4 {
            try removeParts()
            try write("number \(number)", to: database)
            try open()
        }

        XCTAssertEqual(text(at: asideDatabase), "the first one")
        let names = try FileManager.default.contentsOfDirectory(atPath: database.deletingLastPathComponent().path)
        XCTAssertEqual(names.filter { $0.contains("aside") }, ["Database.aside"])
    }

    func test_create_whenTheDatabaseOpens_shouldSetNothingAside() throws {
        try open()
        try open()

        XCTAssertEqual(testee.url, nil)
        XCTAssertEqual(FileManager.default.fileExists(atPath: asideFolder.path), false)
    }

    // MARK: - Take back

    func test_takeBackHandIns_whenTheDatabaseOpensLater_shouldBringBackWhatWaits() throws {
        try makeDatabase { context in
            makeHandIn("waiting", in: context, itemIDs: [nil, "some id of the server"])
            makeHandIn("all files arrived", in: context, itemIDs: ["some other id"])
            makeHandIn("handed in", in: context, itemIDs: ["7"]).isSubmitted = true
            makeHandIn("dismissed", in: context, itemIDs: [nil]).isHiddenOnDashboard = true
        }
        XCTAssertEqual(testee.setAside(), true)
        XCTAssertEqual(FileManager.default.fileExists(atPath: database.path), false)

        takeBack()

        let handIns = (databaseClient.fetch() as [FileSubmission]).sorted { $0.assignmentID < $1.assignmentID }
        XCTAssertEqual(handIns.map(\.assignmentID), ["all files arrived", "waiting"])
        XCTAssertEqual(handIns.map(\.comment), ["some comment", "some comment"])
        XCTAssertEqual(handIns.map(\.isGroupComment), [true, true])
        // THEN the person sees a fault at both, and can try again
        XCTAssertEqual(handIns.last?.state, .failedUpload)
        XCTAssertNotNil(handIns.first?.submissionError)
        XCTAssertEqual(handIns.last?.files.count, 2)
        XCTAssertEqual(Set(handIns.last?.files.map(\.apiID) ?? []), [nil, "some id of the server"])
        XCTAssertEqual(handIns.last?.files.first?.localFileURL.path, "/some/folder/waiting.txt")
        XCTAssertEqual(foundHandIns.count, 1)
        XCTAssertEqual(lostFileCount, 0)

        // WHEN the app starts again
        takeBack()
        // THEN nothing comes two times
        XCTAssertEqual((databaseClient.fetch() as [FileSubmission]).count, 2)
        XCTAssertEqual(testee.url, nil)
    }

    func test_takeBackHandIns_whenItDoesNotOpen_shouldTellThePersonOnce() throws {
        try write(testData.broken, to: database)
        XCTAssertEqual(testee.setAside(), true)

        // WHEN no shared file is on the phone
        takeBack(hasFiles: false)
        // THEN nothing is lost, so nobody hears of it
        XCTAssertEqual(lostFileCount, 0)

        // WHEN there is one
        takeBack()
        takeBack()
        // THEN
        XCTAssertEqual(lostFileCount, 1)
        XCTAssertEqual(foundHandIns, [])
        XCTAssertEqual(text(at: asideDatabase), testData.broken)
    }

    func test_takeBackHandIns_whenItHasEndedTheAppTwice_shouldNotOpenItAgain() throws {
        try makeDatabase { makeHandIn("waiting", in: $0, itemIDs: [nil]) }
        XCTAssertEqual(testee.setAside(), true)
        try write("", to: asideFolder.appendingPathComponent("trying"))
        try write("", to: asideFolder.appendingPathComponent("trying again"))

        takeBack()

        XCTAssertEqual(databaseClient.fetch() as [FileSubmission], [])
        XCTAssertEqual(lostFileCount, 1)
    }

    // MARK: - End

    func test_logout_shouldDeleteItWithTheDatabaseInUse() throws {
        try write(testData.broken, to: database)
        try open()
        XCTAssertNotNil(testee.url)
        let hasEnded = expectation(description: "The files of the person are gone")

        CourseSyncCleanupInteractor(appGroup: nil, session: session)
            .clean()
            .sink { hasEnded.fulfill() }
            .store(in: &subscriptions)
        wait(for: [hasEnded], timeout: 10)

        XCTAssertEqual(testee.url, nil)
        XCTAssertEqual(FileManager.default.fileExists(atPath: database.deletingLastPathComponent().path), false)
    }

    func test_age_shouldEndAfterThirtyDays() throws {
        try write(testData.broken, to: database)
        XCTAssertEqual(testee.setAside(), true)

        Clock.mockNow(Date().addingTimeInterval(29 * testData.day))
        takeBack()
        XCTAssertNotNil(testee.url)

        Clock.mockNow(Date().addingTimeInterval(31 * testData.day))
        takeBack()
        XCTAssertEqual(testee.url, nil)
    }

    // MARK: - Private helpers

    /// As at a start of the app, and closed again.
    private func open() throws {
        let container = NSPersistentContainer.create(appGroup: nil, session: session)
        let coordinator = container.persistentStoreCoordinator
        // Not the empty one in the memory
        XCTAssertEqual(coordinator.persistentStores.map(\.url?.lastPathComponent), ["Database.sqlite"])
        try coordinator.persistentStores.forEach { try coordinator.remove($0) }
    }

    private func takeBack(hasFiles: Bool = true) {
        testee.takeBackHandIns(
            to: databaseClient,
            hasFilesOfNobody: { hasFiles },
            didFindHandIn: { [unowned self] _, assignmentID in foundHandIns.append(assignmentID) },
            didLoseFile: { [unowned self] in lostFileCount += 1 }
        )
    }

    private func makeDatabase(fill: (NSManagedObjectContext) -> Void) throws {
        try FileManager.default.createDirectory(at: database.deletingLastPathComponent(), withIntermediateDirectories: true)
        let container = NSPersistentContainer(name: "Database", managedObjectModel: .core)
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: database)]
        container.loadPersistentStores { XCTAssertNil($1) }
        fill(container.viewContext)
        try container.viewContext.save()
        let coordinator = container.persistentStoreCoordinator
        try coordinator.persistentStores.forEach { try coordinator.remove($0) }
    }

    @discardableResult
    private func makeHandIn(_ name: String, in context: NSManagedObjectContext, itemIDs: [String?]) -> FileSubmission {
        let handIn: FileSubmission = context.insert()
        handIn.courseID = "1"
        handIn.assignmentID = name
        handIn.assignmentName = "some name"
        handIn.comment = "some comment"
        handIn.isGroupComment = true
        handIn.files = Set(itemIDs.map { id in
            let item: FileUploadItem = context.insert()
            item.localFileURL = URL(fileURLWithPath: "/some/folder/\(name).txt")
            item.apiID = id
            item.fileSize = 42
            return item
        })
        return handIn
    }

    private func removeParts() throws {
        for part in UnsentWorkFolder.databaseParts {
            try? FileManager.default.removeItem(at: database.deletingLastPathComponent().appendingPathComponent(part))
        }
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func text(at url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }
}
