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
import Foundation
import TestsFoundation
import XCTest

final class AccountBackupTests: CoreTestCase {

    private static let testData = (
        parent: LoginSession.make(baseURL: .make("https://school.example.com"), userID: "7"),
        other: LoginSession.make(baseURL: .make("https://school.example.com"), userID: "77"),
        lost: LoginSession.make(baseURL: .make("https://school.example.com"), userID: "8")
    )
    private lazy var testData = Self.testData

    private var documents: URL { workingDirectory.appendingPathComponent("AccountBackupTests", isDirectory: true) }

    override func tearDown() {
        try? FileManager.default.removeItem(at: documents)
        super.tearDown()
    }

    func test_keepOut_shouldMarkTheFolderOfEachSavedAccount() throws {
        for session in [testData.parent, testData.lost] {
            try FileManager.default.createDirectory(at: folder(session), withIntermediateDirectories: true)
        }

        AccountBackup.keepOut([testData.parent, testData.other], in: documents)

        XCTAssertEqual(try isOutOfBackup(folder(testData.parent)), true)
        XCTAssertEqual(try isOutOfBackup(folder(testData.lost)), false)
        // An account without files gets no empty folder.
        XCTAssertEqual(FileManager.default.fileExists(atPath: folder(testData.other).path), false)
    }

    func test_keepOut_whenItIsNotPossible_shouldSayItWithoutAPath() throws {
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        let file = documents.appendingPathComponent("some file")
        try Data("some text".utf8).write(to: file)

        // A folder inside of a file.
        AccountBackup.keepOut(file.appendingPathComponent("some account", isDirectory: true))

        XCTAssertEqual(remoteLogHandler.lastErrorName, "Backup mark failed")
        XCTAssertEqual(remoteLogHandler.lastErrorReason?.contains("some"), false)
        XCTAssertEqual(TelemetryScrubber.errorName(AccountBackup.errorName), "Backup mark failed")
    }

    // MARK: - Private helpers

    private func folder(_ session: LoginSession) -> URL {
        documents.appendingPathComponent(session.uniqueID, isDirectory: true)
    }

    /// A new address each time, because one keeps the values that it has read.
    private func isOutOfBackup(_ folder: URL) throws -> Bool? {
        try URL(fileURLWithPath: folder.path, isDirectory: true).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
    }
}
