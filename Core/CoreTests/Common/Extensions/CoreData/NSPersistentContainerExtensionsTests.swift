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
import Foundation
import TestsFoundation
import XCTest

final class NSPersistentContainerExtensionsTests: CoreTestCase {

    func test_isLocked_shouldBeTrueOnlyForFileThatNobodyCanRead() throws {
        let url = workingDirectory.appendingPathComponent("Database.sqlite")

        // WHEN there is no file
        XCTAssertEqual(NSPersistentContainer.isLocked(url), false)

        // WHEN it can be read
        try "some text".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(NSPersistentContainer.isLocked(url), false)

        // WHEN it can not be read, as before the first unlock of the phone
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        XCTAssertEqual(NSPersistentContainer.isLocked(url), true)
    }

    func test_isPhoneFull_shouldBeTrueOnlyWhenThereIsNoSpace() {
        let fileError = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        let sqliteError = NSError(domain: NSCocoaErrorDomain, code: 42, userInfo: [NSSQLiteErrorDomain: 13])
        let outerError = NSError(domain: "some domain", code: 42, userInfo: [NSUnderlyingErrorKey: fileError])

        XCTAssertEqual(NSPersistentContainer.isPhoneFull(fileError), true)
        XCTAssertEqual(NSPersistentContainer.isPhoneFull(sqliteError), true)
        XCTAssertEqual(NSPersistentContainer.isPhoneFull(outerError), true)

        // WHEN the database is broken
        let brokenError = NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError, userInfo: [NSSQLiteErrorDomain: 11])
        // THEN
        XCTAssertEqual(NSPersistentContainer.isPhoneFull(brokenError), false)
    }

    // MARK: - Backup

    func test_create_shouldKeepTheFolderOfTheAccountOutOfTheBackup() throws {
        let session = LoginSession.make(userID: "some user of the backup test")
        let folder = URL.Directories.documents.appendingPathComponent(session.uniqueID, isDirectory: true)
        let database = folder.appendingPathComponent("Offline/Database.sqlite")
        try? FileManager.default.removeItem(at: folder)
        defer { try? FileManager.default.removeItem(at: folder) }

        // WHEN the account opens for the first time
        try open(session)
        // THEN
        XCTAssertEqual(FileManager.default.fileExists(atPath: database.path), true)
        XCTAssertEqual(try isOutOfBackup(folder), true)

        // WHEN the folder is from an older version, without the mark
        try setOutOfBackup(false, folder)
        XCTAssertEqual(try isOutOfBackup(folder), false)
        try open(session)
        // THEN
        XCTAssertEqual(try isOutOfBackup(folder), true)

        // WHEN a logout has taken the files away, and the same person logs in again
        try FileManager.default.removeItem(at: folder.appendingPathComponent("Offline"))
        try open(session)
        // THEN
        XCTAssertEqual(try isOutOfBackup(folder), true)

        // WHEN the whole folder is new
        try FileManager.default.removeItem(at: folder)
        try open(session)
        // THEN
        XCTAssertEqual(try isOutOfBackup(folder), true)
    }

    // MARK: - Private helpers

    /// As at each start of the app. The files are closed again, so that the test can take them away.
    private func open(_ session: LoginSession) throws {
        let container = NSPersistentContainer.create(appGroup: nil, session: session)
        for store in container.persistentStoreCoordinator.persistentStores {
            try container.persistentStoreCoordinator.remove(store)
        }
    }

    /// A new address each time, because one keeps the values that it has read.
    private func isOutOfBackup(_ folder: URL) throws -> Bool? {
        try URL(fileURLWithPath: folder.path, isDirectory: true).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
    }

    private func setOutOfBackup(_ isOut: Bool, _ folder: URL) throws {
        var folder = URL(fileURLWithPath: folder.path, isDirectory: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = isOut
        try folder.setResourceValues(values)
    }
}
