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
    private var foundHandIns: [String] = []
    private var lostFileCount = 0
    private var subscriptions = Set<AnyCancellable>()

    private let session = LoginSession.make(userID: "some user of the aside test")
    private var accountFolder: URL { URL.Directories.documents.appendingPathComponent(session.uniqueID, isDirectory: true) }
    private var databaseURL: URL { URL.Directories.databaseURL(appGroup: nil, session: session) }
    private var place: URL { databaseURL.deletingLastPathComponent() }

    override func setUp() {
        super.setUp()
        try? FileManager.default.removeItem(at: accountFolder)
        testee = .init(database: databaseURL)
        foundHandIns = []
        lostFileCount = 0
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: accountFolder)
        Clock.reset()
        subscriptions.removeAll()
        testee = nil
        super.tearDown()
    }

    // MARK: - Start of the app

    func test_create_whenTheDatabaseIsBroken_shouldSetItAsideAndStartWithANewOne() throws {
        try write(testData.broken, to: databaseURL)

        // WHEN
        try open()
        // THEN
        XCTAssertEqual(textsAside(), [testData.broken])

        // WHEN the app starts again
        try open()
        // THEN the old one stays, because it still does not open
        XCTAssertEqual(textsAside(), [testData.broken])
    }

    func test_create_whenTheDatabaseOpens_shouldSetNothingAside() throws {
        try open()
        try open()

        XCTAssertEqual(testee.urls, [])
        XCTAssertEqual(try names(with: "Database.aside") + names(with: "Database.moving"), [])
    }

    /// 1. A second fault must not delete the database in use.
    func test_create_whenItBreaksAgain_shouldKeepThreeAndDeleteNothing() throws {
        for number in 1...3 {
            try removeParts()
            try write("number \(number)", to: databaseURL)
            try open()
        }
        XCTAssertEqual(textsAside(), ["number 1", "number 2", "number 3"])

        // WHEN there are three already
        try removeParts()
        try write("number 4", to: databaseURL)
        let container = NSPersistentContainer.create(appGroup: nil, session: session)
        // THEN it stays in its place, and the app works from memory
        XCTAssertEqual(container.isOnlyInMemory, true)
        XCTAssertEqual(text(at: databaseURL), "number 4")
        XCTAssertEqual(textsAside(), ["number 1", "number 2", "number 3"])

        // WHEN the first three are old
        Clock.mockNow(Date().addingTimeInterval(31 * testData.day))
        try open()
        // THEN the last one gets its place
        XCTAssertEqual(textsAside(), ["number 4"])
    }

    /// 2. The app can have the database open while the widget starts.
    func test_create_inTheWidgetOrTheShareSheet_shouldMoveNothing() throws {
        try write(testData.broken, to: databaseURL)

        let container = NSPersistentContainer.create(appGroup: nil, session: session, unsentWork: .shared, isExtension: true)

        XCTAssertEqual(container.isOnlyInMemory, true)
        XCTAssertEqual(text(at: databaseURL), testData.broken)
        XCTAssertEqual(testee.urls, [])
    }

    // MARK: - Move

    /// 4. The app can end between any two steps.
    func test_finishMove_whenTheAppEndedInTheMiddle_shouldGoOn() throws {
        let moving = place.appendingPathComponent("Database.moving-42", isDirectory: true)
        let movedParts = ["Database.sqlite-shm", "Database.sqlite-wal", "Database.sqlite"]

        for count in 0...movedParts.count {
            try? FileManager.default.removeItem(at: place)
            try FileManager.default.createDirectory(at: moving, withIntermediateDirectories: true)
            for (index, part) in movedParts.enumerated() {
                try write(part, to: (index < count ? moving : place).appendingPathComponent(part))
            }

            XCTAssertEqual(testee.finishMove(), true)

            let aside = place.appendingPathComponent("Database.aside-42", isDirectory: true)
            XCTAssertEqual(testee.urls, [aside.appendingPathComponent("Database.sqlite", isDirectory: false)], "\(count) moved")
            XCTAssertEqual(movedParts.map { text(at: aside.appendingPathComponent($0)) }, movedParts, "\(count) moved")
            XCTAssertEqual(try names(with: "Database"), ["Database.aside-42"], "\(count) moved")
        }
    }

    func test_finishMove_whenThereIsANewDatabaseAlready_shouldLeaveItAlone() throws {
        let moving = place.appendingPathComponent("Database.moving-42", isDirectory: true)
        try write("old", to: moving.appendingPathComponent("Database.sqlite"))
        try write("new", to: databaseURL)
        try write("new", to: place.appendingPathComponent("Database.sqlite-wal"))

        XCTAssertEqual(testee.finishMove(), true)

        XCTAssertEqual(textsAside(), ["old"])
        XCTAssertEqual(text(at: databaseURL), "new")
        XCTAssertEqual(text(at: place.appendingPathComponent("Database.sqlite-wal")), "new")
    }

    /// The rest of the database would get into a new one.
    func test_create_whenAMoveCannotEnd_shouldWorkFromMemory() throws {
        let moving = place.appendingPathComponent("Database.moving-42", isDirectory: true)
        try write("old", to: moving.appendingPathComponent("Database.sqlite"))
        try write("in the way", to: place.appendingPathComponent("Database.aside-42/some file"))

        for isExtension in [false, true] {
            let container = NSPersistentContainer.create(appGroup: nil, session: session, unsentWork: .shared, isExtension: isExtension)
            XCTAssertEqual(container.isOnlyInMemory, true, "extension: \(isExtension)")
            XCTAssertEqual(testee.isMoving, true)
            XCTAssertEqual(FileManager.default.fileExists(atPath: databaseURL.path), false)
        }

        // WHEN nothing is in the way any more
        try FileManager.default.removeItem(at: place.appendingPathComponent("Database.aside-42"))
        try open()
        // THEN
        XCTAssertEqual(testee.isMoving, false)
        XCTAssertEqual(textsAside(), ["old"])
    }

    func test_create_inTheWidgetOrTheShareSheetDuringAMove_shouldWorkFromMemory() throws {
        try write("old", to: place.appendingPathComponent("Database.moving-42/Database.sqlite-wal"))
        try write("old", to: databaseURL)

        let container = NSPersistentContainer.create(appGroup: nil, session: session, unsentWork: .shared, isExtension: true)

        XCTAssertEqual(container.isOnlyInMemory, true)
        XCTAssertEqual(try names(with: "Database"), ["Database.moving-42", "Database.sqlite"])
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
        XCTAssertEqual(FileManager.default.fileExists(atPath: databaseURL.path), false)

        takeBack()

        XCTAssertEqual(handIns.map(\.assignmentID), ["all files arrived", "waiting"])
        XCTAssertEqual(handIns.map(\.comment), ["some comment", "some comment"])
        XCTAssertEqual(handIns.map(\.isGroupComment), [true, true])
        // THEN the person sees a fault at both, and can try again
        XCTAssertEqual(handIns.last?.state, .failedUpload)
        XCTAssertNotNil(handIns.first?.submissionError)
        XCTAssertEqual(handIns.last?.files.count, 2)
        XCTAssertEqual(Set(handIns.last?.files.map(\.apiID) ?? []), [nil, "some id of the server"])
        XCTAssertEqual(handIns.last?.files.first?.localFileURL.path, "/some/share-submit/waiting/name.txt")
        XCTAssertEqual(foundHandIns.count, 1)
        XCTAssertEqual(lostFileCount, 0)
        XCTAssertEqual(testee.urls, [])
    }

    /// 5. The app can end after the save, and before the old database is gone.
    func test_takeBackHandIns_whenAHandInIsBackAlready_shouldNotBringItTwoTimes() throws {
        try makeDatabase { context in
            makeHandIn("back already", in: context, itemIDs: [nil])
            makeHandIn("still missing", in: context, itemIDs: [nil])
        }
        XCTAssertEqual(testee.setAside(), true)
        // Another folder of the app, as after an update
        makeHandIn("back already", in: databaseClient, itemIDs: [nil], root: "/some/other")
        try databaseClient.save()

        takeBack()

        XCTAssertEqual(handIns.map(\.assignmentID), ["back already", "still missing"])
        XCTAssertEqual(foundHandIns, ["still missing"])
        XCTAssertEqual(testee.urls, [])
    }

    func test_takeBackHandIns_whenItDoesNotOpen_shouldTellThePersonOnceForEachDatabase() throws {
        // WHEN the app cannot find out if a file is lost
        try setBrokenAside()
        takeBack(hasFiles: nil)
        // THEN nobody hears a word that is perhaps wrong
        XCTAssertEqual(lostFileCount, 0)

        // WHEN it can
        takeBack()
        takeBack()
        // THEN
        XCTAssertEqual(lostFileCount, 1)

        // WHEN there is a second fault
        try setBrokenAside()
        takeBack()
        takeBack()
        // THEN the person hears of that one too
        XCTAssertEqual(lostFileCount, 2)
        XCTAssertEqual(testee.urls.count, 2)

        // WHEN there is a third one without a lost file
        try setBrokenAside()
        takeBack(hasFiles: false)
        // THEN
        XCTAssertEqual(lostFileCount, 2)
        XCTAssertEqual(foundHandIns, [])
    }

    func test_urlsThatCanOpen_shouldLeaveOutWhatTheOwnAccountHasTried() throws {
        try setBrokenAside()
        XCTAssertEqual(testee.urlsThatCanOpen, testee.urls)
        XCTAssertEqual(testee.hasBrokenOnes, false)

        takeBack(hasFiles: nil)

        XCTAssertEqual(testee.urls.count, 1)
        XCTAssertEqual(testee.urlsThatCanOpen, [])
        XCTAssertEqual(testee.hasBrokenOnes, true)
    }

    func test_takeBackHandIns_shouldAskForTheFilesOfTheTimeOfEachDatabase() throws {
        let dates = [100, 200].map { Date(timeIntervalSince1970: $0) }
        for date in dates {
            Clock.mockNow(date)
            try setBrokenAside()
        }
        var times: [[Date]] = []

        testee.takeBackHandIns(
            to: databaseClient,
            hasFilesOfNobody: { beginning, end, _ in
                times.append([beginning, end])
                return nil
            },
            didFindHandIn: { _, _ in },
            didLoseFile: {}
        )

        XCTAssertEqual(times, [[.distantPast, dates[0]], [dates[0], dates[1]]])
    }

    func test_takeBackHandIns_whenItHasEndedTheAppTwice_shouldNotOpenItAgain() throws {
        try makeDatabase { makeHandIn("waiting", in: $0, itemIDs: [nil]) }
        XCTAssertEqual(testee.setAside(), true)
        let folder = try XCTUnwrap(testee.urls.first).deletingLastPathComponent()
        try write("", to: folder.appendingPathComponent("trying"))
        try write("", to: folder.appendingPathComponent("trying again"))

        takeBack()

        XCTAssertEqual(handIns, [])
        XCTAssertEqual(lostFileCount, 1)
    }

    /// The answer for an upload can open the account on another thread.
    func test_create_onTwoThreads_shouldBringBackEachHandInOnce() throws {
        for round in 1...5 {
            try? FileManager.default.removeItem(at: place)
            try makeDatabase { makeHandIn("waiting", in: $0, itemIDs: [nil]) }
            XCTAssertEqual(testee.setAside(), true)

            DispatchQueue.concurrentPerform(iterations: 2) { _ in
                _ = NSPersistentContainer.create(appGroup: nil, session: session)
            }

            let context = NSPersistentContainer.create(appGroup: nil, session: session).newBackgroundContext()
            let count = context.performAndWait { (context.fetch() as [FileSubmission]).count }
            XCTAssertEqual(count, 1, "round \(round)")
            XCTAssertEqual(testee.urls, [])
        }
    }

    // MARK: - End

    func test_logout_shouldDeleteItWithTheDatabaseInUse() throws {
        try write(testData.broken, to: databaseURL)
        try open()
        XCTAssertEqual(testee.urls.count, 1)
        let hasEnded = expectation(description: "The files of the person are gone")

        CourseSyncCleanupInteractor(appGroup: nil, session: session)
            .clean()
            .sink { hasEnded.fulfill() }
            .store(in: &subscriptions)
        wait(for: [hasEnded], timeout: 10)

        XCTAssertEqual(testee.urls, [])
        XCTAssertEqual(FileManager.default.fileExists(atPath: place.path), false)
    }

    func test_age_shouldEndAfterThirtyDaysIfItIsSettled() throws {
        try setBrokenAside()

        // WHEN the app could never find out if a file is lost
        Clock.mockNow(Date().addingTimeInterval(31 * testData.day))
        takeBack(hasFiles: nil)
        // THEN
        XCTAssertEqual(testee.urls.count, 1)

        // WHEN the person has heard of it
        takeBack()
        // THEN
        XCTAssertEqual(lostFileCount, 1)
        XCTAssertEqual(testee.urls, [])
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

    private var handIns: [FileSubmission] {
        (databaseClient.fetch() as [FileSubmission]).sorted { $0.assignmentID < $1.assignmentID }
    }

    private func setBrokenAside() throws {
        try write(testData.broken, to: databaseURL)
        XCTAssertEqual(testee.setAside(), true)
    }

    /// The oldest one first.
    private func textsAside() -> [String?] { testee.urls.map(text) }

    private func names(with prefix: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: place.path).filter { $0.hasPrefix(prefix) }.sorted()
    }

    private func takeBack(hasFiles: Bool? = true) {
        testee.takeBackHandIns(
            to: databaseClient,
            hasFilesOfNobody: { _, _, _ in hasFiles },
            didFindHandIn: { [unowned self] _, assignmentID in foundHandIns.append(assignmentID) },
            didLoseFile: { [unowned self] in lostFileCount += 1 }
        )
    }

    private func makeDatabase(fill: (NSManagedObjectContext) -> Void) throws {
        try FileManager.default.createDirectory(at: databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let container = NSPersistentContainer(name: "Database", managedObjectModel: .core)
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: databaseURL)]
        container.loadPersistentStores { XCTAssertNil($1) }
        fill(container.viewContext)
        try container.viewContext.save()
        let coordinator = container.persistentStoreCoordinator
        try coordinator.persistentStores.forEach { try coordinator.remove($0) }
    }

    @discardableResult
    private func makeHandIn(_ name: String, in context: NSManagedObjectContext, itemIDs: [String?], root: String = "/some") -> FileSubmission {
        let handIn: FileSubmission = context.insert()
        handIn.courseID = "1"
        handIn.assignmentID = name
        handIn.assignmentName = "some name"
        handIn.comment = "some comment"
        handIn.isGroupComment = true
        handIn.files = Set(itemIDs.map { id in
            let item: FileUploadItem = context.insert()
            item.localFileURL = URL(fileURLWithPath: "\(root)/share-submit/\(name)/name.txt")
            item.apiID = id
            item.fileSize = 42
            return item
        })
        return handIn
    }

    private func removeParts() throws {
        for part in UnsentWorkFolder.databaseParts {
            try? FileManager.default.removeItem(at: place.appendingPathComponent(part))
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
