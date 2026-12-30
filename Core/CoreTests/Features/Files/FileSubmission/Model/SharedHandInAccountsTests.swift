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

final class SharedHandInAccountsTests: CoreTestCase {

    private var testee: SharedHandInAccounts!
    private var openCount = 0
    private var searchCount = 0
    private var isBroken = false

    private let account = LoginSession.make(userID: "some user of the accounts test")
    private var accountFolder: URL { URL.Directories.documents.appendingPathComponent(account.uniqueID, isDirectory: true) }

    override func setUp() {
        super.setUp()
        try? FileManager.default.removeItem(at: accountFolder)
        openCount = 0
        searchCount = 0
        isBroken = false
        testee = .init(
            databaseURL: { [unowned self] in
                searchCount += 1
                return URL.Directories.databaseURL(appGroup: nil, session: $0)
            },
            openDatabase: { [unowned self] _ in
                openCount += 1
                return isBroken ? makeDatabaseInMemory() : makeDatabase()
            }
        )
    }

    override func tearDown() {
        testee = nil
        try? FileManager.default.removeItem(at: accountFolder)
        super.tearDown()
    }

    func test_assembly_shouldLookForTheAccountOfAnUploadOnce() throws {
        LoginSession.add(account)
        let taskID = try makeTaskID()

        let first = testee.assembly(forTask: taskID)
        let count = searchCount
        let second = testee.assembly(forTask: taskID)

        XCTAssertNotNil(first)
        XCTAssertEqual(first === second, true)
        XCTAssertGreaterThan(count, 0)
        XCTAssertEqual(searchCount, count)
        XCTAssertEqual(openCount, 1)
    }

    func test_assembly_whenNobodyKnowsTheUpload_shouldLookOnceUntilAnAccountOpens() {
        let taskID = "x-coredata://some-database/FileUploadItem/p1"
        XCTAssertNil(testee.assembly(forTask: taskID))
        let count = searchCount
        XCTAssertNil(testee.assembly(forTask: taskID))
        XCTAssertEqual(searchCount, count)

        // WHEN
        _ = testee.add(currentSession, database: database, api: api)
        XCTAssertNil(testee.assembly(forTask: taskID))
        // THEN
        XCTAssertGreaterThan(searchCount, count)
    }

    func test_assembly_whenTheDatabaseDoesNotOpen_shouldNotTryAtEachStep() throws {
        LoginSession.add(account)
        let taskID = try makeTaskID()
        isBroken = true

        XCTAssertNil(testee.assembly(forTask: taskID))
        XCTAssertNil(testee.assembly(forTask: taskID))

        XCTAssertEqual(openCount, 1)
    }

    /// The view has the key of the parent.
    func test_forget_whenAParentLogsOut_shouldAlsoForgetTheViewOfTheChild() throws {
        LoginSession.add(account)
        let taskID = try makeTaskID()
        XCTAssertNotNil(testee.assembly(forTask: taskID))

        // WHEN the view goes with the login of somebody else
        LoginSession.remove(account)
        testee.forget(.make(userID: "some parent"))

        // THEN
        XCTAssertNil(testee.assembly(forTask: taskID))
        XCTAssertEqual(openCount, 1)
    }

    // MARK: - Private helpers

    private func makeDatabase() -> NSPersistentContainer { .create(appGroup: nil, session: account) }

    private func makeDatabaseInMemory() -> NSPersistentContainer {
        let session = LoginSession.make(userID: "some broken user of the accounts test")
        let folder = URL.Directories.documents.appendingPathComponent(session.uniqueID, isDirectory: true)
        let url = URL.Directories.databaseURL(appGroup: nil, session: session)
        defer { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "no database".write(to: url, atomically: true, encoding: .utf8)
        return .create(appGroup: nil, session: session, unsentWork: .shared, isExtension: true)
    }

    /// - returns: The name of an upload in the database of the account.
    private func makeTaskID() throws -> String {
        let id = try XCTUnwrap(makeDatabase().persistentStoreCoordinator.persistentStores.first?.identifier)
        return "x-coredata://\(id)/FileUploadItem/p1"
    }
}
