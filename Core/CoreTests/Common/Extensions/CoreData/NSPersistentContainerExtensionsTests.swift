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
}
