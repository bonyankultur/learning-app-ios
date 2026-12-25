//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

import CombineSchedulers
@testable import Core
import XCTest

class CourseSyncCleanupInteractorTests: XCTestCase {

    func testSharedOfflineDirectoryForUserDeleted() throws {
        // MARK: - GIVEN
        // MARK: This should be deleted
        let mockSession = LoginSession.make(baseURL: URL(string: "https://test.instructure.com")!, userID: "testUserID")
        let dbURL = URL.Directories.databaseURL(appGroup: "group.com.instructure.icanvas", session: mockSession)
        try write("test", to: dbURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dbURL.path))

        // MARK: This user's files should be left intact
        let anotherMockSession = LoginSession.make(baseURL: URL(string: "https://test.instructure.com")!, userID: "testUserID2")
        let anotherDbURL = URL.Directories.databaseURL(appGroup: "group.com.instructure.icanvas", session: anotherMockSession)
        try write("test", to: anotherDbURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: anotherDbURL.path))

        // MARK: - WHEN
        let testee = CourseSyncCleanupInteractor(appGroup: "group.com.instructure.icanvas", session: mockSession)
        XCTAssertFinish(testee.clean(scheduler: .main), timeout: 1)

        // MARK: - THEN
        XCTAssertFalse(FileManager.default.fileExists(atPath: dbURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: anotherDbURL.path))
    }

    func testApplicationOfflineDirectoryForUserDeleted() throws {
        // MARK: - GIVEN
        // MARK: This should be deleted
        let mockSession = LoginSession.make(baseURL: URL(string: "https://test.instructure.com")!, userID: "testUserID")
        let dbURL = URL.Directories.documents.appendingPathComponent("\(mockSession.uniqueID)/Offline/Files/courseFolder/fileFolder/image.jpg")
        try write("test", to: dbURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dbURL.path))

        // MARK: This user's files should be left intact
        let anotherMockSession = LoginSession.make(baseURL: URL(string: "https://test.instructure.com")!, userID: "testUserID2")
        let anotherDbURL = URL.Directories.documents.appendingPathComponent("\(anotherMockSession.uniqueID)/Offline/Files/courseFolder/fileFolder/image.jpg")
        try write("test", to: anotherDbURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: anotherDbURL.path))

        // MARK: - WHEN
        let testee = CourseSyncCleanupInteractor(appGroup: nil, session: mockSession)
        XCTAssertFinish(testee.clean(scheduler: .main))

        // MARK: - THEN
        XCTAssertFalse(FileManager.default.fileExists(atPath: dbURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: anotherDbURL.path))
    }

    func test_clean_onItsOwnQueue_shouldAlwaysDelete() throws {
        let session = LoginSession.make(userID: "some id")
        let testee = CourseSyncCleanupInteractor(appGroup: nil, session: session)
        let file = URL.Directories.documents.appendingPathComponent("\(session.uniqueID)/Offline/some file.txt")

        // The deletion was left out only now and then
        for _ in 0..<200 {
            try write("test", to: file)
            XCTAssertFinish(testee.clean(), timeout: 5)
            XCTAssertEqual(FileManager.default.fileExists(atPath: file.path), false)
        }
    }

    // MARK: - Accounts without a logout

    func test_deleteFolders_shouldKeepTheFolderThatASavedAccountShares() throws {
        let saved = LoginSession.make(baseURL: try XCTUnwrap(URL(string: "https://school.example.com")), userID: "7")
        // The folder has no port in its name
        let otherPort = LoginSession.make(baseURL: try XCTUnwrap(URL(string: "https://school.example.com:8443")), userID: "7")
        let removed = LoginSession.make(baseURL: saved.baseURL, userID: "8")
        try [saved, removed].forEach { try write("test", to: offlineFile(of: $0)) }
        addTeardownBlock { [saved, removed].forEach { try? FileManager.default.removeItem(at: self.offlineFile(of: $0)) } }

        deleteFolders(of: [otherPort, removed], saved: [saved])

        XCTAssertEqual(exists(saved), true)
        XCTAssertEqual(exists(removed), false)
    }

    func test_deleteFolders_whenTheListCannotBeRead_shouldDeleteNothing() throws {
        let removed = LoginSession.make(baseURL: try XCTUnwrap(URL(string: "https://school.example.com")), userID: "8")
        try write("test", to: offlineFile(of: removed))
        addTeardownBlock { try? FileManager.default.removeItem(at: self.offlineFile(of: removed)) }

        deleteFolders(of: [removed], saved: nil)

        XCTAssertEqual(exists(removed), true)
    }

    // MARK: - Private helpers

    private func deleteFolders(of removed: Set<LoginSession>, saved: Set<LoginSession>?) {
        let queue = DispatchQueue(label: "CourseSyncCleanupInteractorTests")
        CourseSyncCleanupInteractor.deleteFolders(of: removed, savedSessions: saved, queue: queue)
        queue.sync {}
    }

    private func offlineFile(of session: LoginSession) -> URL {
        URL.Directories.documents.appendingPathComponent("\(session.uniqueID)/Offline/some file.txt")
    }

    private func exists(_ session: LoginSession) -> Bool {
        FileManager.default.fileExists(atPath: offlineFile(of: session).path)
    }

    private func write(_ string: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try string.data(using: .utf8)!.write(to: file)
    }
}
