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

final class LostSharedCopiesTests: CoreTestCase {

    private static let testData = (
        account: LoginSession.make(userID: "7"),
        other: LoginSession.make(userID: "8"),
        day: 24 * 60 * 60 as TimeInterval
    )
    private lazy var testData = Self.testData

    private let queue = DispatchQueue(label: "LostSharedCopiesTests")
    private var folder: URL { workingDirectory.appendingPathComponent("LostSharedCopiesTests", isDirectory: true) }
    private var root: URL { folder.appendingPathComponent("share-submit", isDirectory: true) }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    func test_delete_shouldKeepOnlyWhatIsNewOrKnown() throws {
        try makeCopies(["known", "known by other", "lost"], age: testData.day + 60)
        try makeCopies(["new"], age: testData.day - 60)
        // The first part of the path was another one before an update of the app.
        try makeDatabase(of: testData.account, urls: [URL(fileURLWithPath: "/some/old/path/share-submit/known/name.txt")])
        try makeDatabase(of: testData.other, urls: [root.appendingPathComponent("known by other/picked/name.txt")])

        delete(saved: [testData.account, testData.other])

        XCTAssertEqual(try copies(), ["known", "known by other", "new"])
    }

    func test_delete_whenHandInIsFinished_shouldDeleteTheEmptyFolders() throws {
        try makeCopies(["empty", "empty photo", "known"], age: testData.day + 60)
        try makeCopies(["new"], age: testData.day - 60)
        for name in ["empty", "empty photo", "new"] {
            try FileManager.default.removeItem(at: root.appendingPathComponent("\(name)/name.txt"))
        }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("empty photo/picked"), withIntermediateDirectories: false)
        try makeDatabase(of: testData.account, urls: ["empty/name.txt", "empty photo/picked/name.txt", "known/name.txt"].map {
            root.appendingPathComponent($0)
        })

        delete(saved: [testData.account])

        XCTAssertEqual(try copies(), ["known", "new"])
    }

    func test_delete_whenAccountHasLeftThePhone_shouldDeleteItsCopies() throws {
        try makeCopies(["known", "lost"], age: testData.day + 60)
        try makeDatabase(of: testData.account, urls: [root.appendingPathComponent("known/name.txt")])
        try makeDatabase(of: testData.other, urls: [root.appendingPathComponent("lost/name.txt")])

        delete(saved: [testData.account])

        XCTAssertEqual(try copies(), ["known"])
    }

    func test_delete_whenOnlyTheChildsViewIsSaved_shouldAlsoAskTheDatabaseOfTheParent() throws {
        try makeCopies(["known"], age: testData.day + 60)
        try makeDatabase(of: testData.account, urls: [root.appendingPathComponent("known/name.txt")])

        delete(saved: [testData.account.childView(of: .make(id: "42"))])

        XCTAssertEqual(try copies(), ["known"])
    }

    func test_delete_whenNobodyIsLoggedIn_shouldDeleteAllOldCopies() throws {
        try makeCopies(["lost"], age: testData.day + 60)

        delete(saved: [])

        XCTAssertEqual(try copies(), [])
    }

    func test_delete_whenTheAccountsCannotBeRead_shouldDeleteNothing() throws {
        try makeCopies(["lost"], age: testData.day + 60)

        delete(saved: nil)

        XCTAssertEqual(try copies(), ["lost"])
    }

    func test_delete_whenADatabaseCannotBeRead_shouldDeleteNothingAndLeaveItAlone() throws {
        try makeCopies(["empty", "lost"], age: testData.day + 60)
        try FileManager.default.removeItem(at: root.appendingPathComponent("empty/name.txt"))
        try makeDatabase(of: testData.account, urls: [])
        let brokenURL = databaseURL(of: testData.other)
        try FileManager.default.createDirectory(at: brokenURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "some text".write(to: brokenURL, atomically: true, encoding: .utf8)

        delete(saved: [testData.account, testData.other])

        XCTAssertEqual(try copies(), ["lost"])
        XCTAssertEqual(try String(contentsOf: brokenURL, encoding: .utf8), "some text")
    }

    // MARK: - Database that did not open

    func test_delete_whenADatabaseIsSetAside_shouldKeepItsCopies() throws {
        try makeCopies(["known", "lost"], age: testData.day + 60)
        try makeDatabase(of: testData.account, urls: [root.appendingPathComponent("known/name.txt")])
        XCTAssertEqual(AsideAccountDatabase(database: databaseURL(of: testData.account)).setAside(), true)

        // WHEN it can be read
        delete(saved: [testData.account])
        // THEN
        XCTAssertEqual(try copies(), ["known"])

        // WHEN it is broken, it can know any of them
        try makeCopies(["perhaps known"], age: testData.day + 60)
        try "no database".write(
            to: XCTUnwrap(AsideAccountDatabase(database: databaseURL(of: testData.account)).urls.first),
            atomically: true,
            encoding: .utf8
        )
        delete(saved: [testData.account])
        // THEN
        XCTAssertEqual(try copies(), ["known", "perhaps known"])
    }

    /// 3. Nobody may hear that a file was not sent if its hand-in is fine.
    func test_foldersOfNobody_shouldLeaveOutWhatADatabaseKnows() throws {
        XCTAssertEqual(foldersOfNobody(), [])

        // WHEN a hand-in of the same person stands in the database in use, and one in that of somebody else
        try makeCopies(["known", "known by other", "lost"], age: 60)
        try makeDatabase(of: testData.other, urls: [root.appendingPathComponent("known by other/name.txt")])
        // THEN
        XCTAssertEqual(foldersOfNobody(known: ["known"]), ["lost"])

        // WHEN the person shared it before or after the time of the broken database
        XCTAssertEqual(foldersOfNobody(known: ["known"], after: Clock.now - 30), [])
        XCTAssertEqual(foldersOfNobody(known: ["known"], until: Clock.now - 90), [])

        // WHEN another database cannot be read
        try "no database".write(to: databaseURL(of: testData.other), atomically: true, encoding: .utf8)
        // THEN the app does not know it
        XCTAssertEqual(foldersOfNobody(known: ["known"]), nil)
    }

    func test_foldersOfNobody_whenTheViewOfAChildIsSaved_shouldStillLeaveOutTheParent() throws {
        try makeCopies(["lost"], age: 60)
        try FileManager.default.createDirectory(at: databaseURL(of: testData.account).deletingLastPathComponent(), withIntermediateDirectories: true)
        try "no database".write(to: databaseURL(of: testData.account), atomically: true, encoding: .utf8)
        let child = testData.account.childView(of: .make(id: "42"))

        XCTAssertEqual(foldersOfNobody(saved: [testData.account, child]), ["lost"])
    }

    func test_logout_shouldDeleteTheFilesOfADatabaseThatDoesNotOpen() throws {
        try makeCopies(["known by other", "only in the broken one"], age: 60)
        try makeDatabase(of: testData.other, urls: [root.appendingPathComponent("known by other/name.txt")])

        // WHEN nothing is set aside
        makeTestee(saved: [testData.account, testData.other]).deleteFilesOfUnreadDatabases(of: testData.account, isOnlyInMemory: false)
        // THEN
        XCTAssertEqual(try copies(), ["known by other", "only in the broken one"])

        // WHEN
        let database = databaseURL(of: testData.account)
        try FileManager.default.createDirectory(at: database.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "no database".write(to: database, atomically: true, encoding: .utf8)
        XCTAssertEqual(AsideAccountDatabase(database: database).setAside(), true)
        try makeCopies(["newer"], age: -60)
        makeTestee(saved: [testData.account, testData.other]).deleteFilesOfUnreadDatabases(of: testData.account, isOnlyInMemory: false)
        // THEN
        XCTAssertEqual(try copies(), ["known by other", "newer"])
    }

    func test_logout_whenTheDatabaseIsOnlyInMemory_shouldDeleteTheFilesUpToNow() throws {
        try makeCopies(["known by other", "of this person"], age: 60)
        try makeDatabase(of: testData.other, urls: [root.appendingPathComponent("known by other/name.txt")])

        makeTestee(saved: [testData.account, testData.other]).deleteFilesOfUnreadDatabases(of: testData.account, isOnlyInMemory: true)

        XCTAssertEqual(try copies(), ["known by other"])
    }

    func test_twoAccountsWithABrokenDatabase_shouldNotWaitForEachOther() throws {
        try makeCopies(["lost"], age: testData.day + 60)
        for account in [testData.account, testData.other] {
            try writeBrokenDatabase(of: account)
            XCTAssertEqual(AsideAccountDatabase(database: databaseURL(of: account)).setAside(), true)
        }
        // WHEN the other account has not been open since
        XCTAssertEqual(foldersOfNobody(), nil)

        // WHEN it has, and its database does not open
        AsideAccountDatabase(database: databaseURL(of: testData.other)).takeBackHandIns(
            to: databaseClient,
            hasFilesOfNobody: { _, _, _ in nil },
            didFindHandIn: { _, _ in },
            didLoseFile: {}
        )
        // THEN the app can tell the person
        XCTAssertEqual(foldersOfNobody(), ["lost"])

        // WHEN it is about the deletion, the file can still be one of the other account
        delete(saved: [testData.account, testData.other])
        makeTestee(saved: [testData.account, testData.other]).deleteFilesOfUnreadDatabases(of: testData.account, isOnlyInMemory: false)
        // THEN
        XCTAssertEqual(try copies(), ["lost"])
    }

    func test_duringAMove_shouldNotKnowAndDeleteNothing() throws {
        try makeCopies(["perhaps known"], age: testData.day + 60)
        try makeDatabase(of: testData.other, urls: [])
        let moving = databaseURL(of: testData.other).deletingLastPathComponent().appendingPathComponent("Database.moving-42", isDirectory: true)
        try FileManager.default.createDirectory(at: moving, withIntermediateDirectories: true)

        XCTAssertEqual(foldersOfNobody(), nil)
        delete(saved: [testData.account, testData.other])
        XCTAssertEqual(try copies(), ["perhaps known"])

        // WHEN the move has ended
        try FileManager.default.removeItem(at: moving)
        delete(saved: [testData.account, testData.other])
        // THEN
        XCTAssertEqual(try copies(), [])
    }

    // MARK: - Private helpers

    private func writeBrokenDatabase(of session: LoginSession) throws {
        let url = databaseURL(of: session)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "no database".write(to: url, atomically: true, encoding: .utf8)
    }

    private func makeTestee(saved: Set<LoginSession>?) -> LostSharedCopies {
        LostSharedCopies(
            root: root,
            savedSessions: { saved },
            databaseURL: databaseURL,
            queue: queue
        )
    }

    private func foldersOfNobody(
        known: Set<String> = [],
        after beginning: Date = .distantPast,
        until end: Date = Clock.now,
        saved: Set<LoginSession>? = nil
    ) -> [String]? {
        makeTestee(saved: saved ?? [testData.account, testData.other])
            .foldersOfNobody(besides: testData.account, after: beginning, until: end, known: known)?
            .map(\.lastPathComponent)
            .sorted()
    }

    private func delete(saved: Set<LoginSession>?) {
        makeTestee(saved: saved).delete()
        queue.sync {}
    }

    private func databaseURL(of session: LoginSession) -> URL {
        folder.appendingPathComponent("\(session.uniqueID)/Database.sqlite")
    }

    private func copies() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
    }

    /// The date of the file itself is old, as after a copy. Only the one of the folder counts.
    private func makeCopies(_ names: [String], age: TimeInterval) throws {
        for name in names {
            let copy = root.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
            let file = copy.appendingPathComponent("name.txt")
            try "some text".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.creationDate: Date.make(year: 2020, month: 9, day: 15)], ofItemAtPath: file.path)
            try FileManager.default.setAttributes([.creationDate: Clock.now - age], ofItemAtPath: copy.path)
        }
    }

    private func makeDatabase(of session: LoginSession, urls: [URL]) throws {
        let url = databaseURL(of: session)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let container = NSPersistentContainer(name: "Database", managedObjectModel: .core)
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: url)]
        container.loadPersistentStores { XCTAssertNil($1) }
        let handIn: FileSubmission = container.viewContext.insert()
        handIn.courseID = "1"
        handIn.assignmentID = "2"
        handIn.assignmentName = "some name"
        for url in urls {
            let item: FileUploadItem = container.viewContext.insert()
            item.localFileURL = url
            item.fileSubmission = handIn
        }
        try container.viewContext.save()
        let coordinator = container.persistentStoreCoordinator
        try coordinator.persistentStores.forEach { try coordinator.remove($0) }
    }
}
