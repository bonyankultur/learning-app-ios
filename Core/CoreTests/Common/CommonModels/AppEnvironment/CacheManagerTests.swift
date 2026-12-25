//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import CoreData
import XCTest
@testable import Core

class CacheManagerTests: CoreTestCase {
    let rnManifestURL = URL.Directories.documents
        .appendingPathComponent("RCTAsyncLocalStorage_V1")
        .appendingPathComponent("manifest.json")

    var backupEntries: Set<LoginSession>!
    var backupManifest: Data?

    override func setUp() {
        super.setUp()
        backupManifest = try? Data(contentsOf: rnManifestURL)
    }

    override func tearDown() {
        super.tearDown()
        try? backupManifest?.write(to: rnManifestURL, options: .atomic)
    }

    func write(_ string: String, in dir: URL) -> URL {
        let url = dir.appendingPathComponent("string.txt")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try! string.data(using: .utf8)!.write(to: url)
        return url
    }

    func testBundleVersion() {
        XCTAssertNotEqual(CacheManager.bundleVersion, 0)
    }

    func testResetAppNotNecessary() {
        UserDefaults.standard.setValue(false, forKey: "reset_cache_on_next_launch")
        CacheManager.resetAppIfNecessary()
        XCTAssertEqual(UserDefaults.standard.dictionaryRepresentation()["reset_cache_on_next_launch"] as? Bool, false)
    }

    func testResetAppNecessary() {
        UserDefaults.standard.setValue(true, forKey: "reset_cache_on_next_launch")
        let doc = write("doc", in: URL.Directories.documents)
        LoginSession.add(LoginSession.make())
        CacheManager.resetAppIfNecessary()
        XCTAssertNil(UserDefaults.standard.dictionaryRepresentation()["reset_cache_on_next_launch"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: doc.path))
        XCTAssert(LoginSession.sessions.isEmpty)
    }

    /// The app opens the database before this. If its file went, nothing could be saved until the next start.
    func test_resetAppIfNecessary_shouldEmptyTheOpenDatabaseAndKeepItsFile() throws {
        UserDefaults.standard.setValue(true, forKey: "reset_cache_on_next_launch")
        let container = NSPersistentContainer.shared
        UnsentWorkFolder.shared.removeAll(in: container)
        let unsentWork = write("some work", in: UnsentWorkFolder.shared.uploads.appendingPathComponent("CacheManagerTests"))
        try saveFile(in: container)
        XCTAssertEqual(numberOfFiles(in: container), 1)

        CacheManager.resetAppIfNecessary()

        XCTAssertEqual(numberOfFiles(in: container), 0)
        XCTAssertEqual(FileManager.default.fileExists(atPath: unsentWork.path), false)
        XCTAssertEqual(FileManager.default.fileExists(atPath: UnsentWorkFolder.shared.database.path), true)

        // WHEN a new file is added
        try saveFile(in: container)
        // THEN
        XCTAssertEqual(numberOfFiles(in: container), 1)
        UnsentWorkFolder.shared.removeAll(in: container)
    }

    private func saveFile(in container: NSPersistentContainer) throws {
        let context = container.newBackgroundContext()
        try context.performAndWait {
            let file: File = context.insert()
            file.filename = "some name"
            try context.save()
        }
    }

    private func numberOfFiles(in container: NSPersistentContainer) -> Int {
        let context = container.newBackgroundContext()
        return context.performAndWait { (context.fetch() as [File]).count }
    }

    func testClearNoNeeded() {
        UserDefaults.standard.set(CacheManager.bundleVersion, forKey: "lastDeletedAt")
        let cache = write("cache", in: URL.Directories.caches)
        CacheManager.clearIfNeeded()
        XCTAssertTrue(FileManager.default.fileExists(atPath: cache.path))
        try? FileManager.default.removeItem(at: cache)
    }

    func testClearNeeded() {
        UserDefaults.standard.set(-1, forKey: "lastDeletedAt")
        environment.userDefaults?.showGradesOnDashboard = true
        let cache = write("cache", in: URL.Directories.caches)
        let doc = write("doc", in: URL.Directories.documents)
        CacheManager.clearIfNeeded()
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: doc.path))
        XCTAssertEqual(UserDefaults.standard.integer(forKey: "lastDeletedAt"), CacheManager.bundleVersion)
        try? FileManager.default.removeItem(at: doc)
        XCTAssertEqual(environment.userDefaults?.showGradesOnDashboard, true)
    }

    func test_clear_shouldKeepWaitingCrashReports() {
        let folder = URL.Directories.caches.appendingPathComponent("io.sentry")
        let report = write("some report", in: folder)
        let cache = write("some cache", in: URL.Directories.caches)

        CacheManager.clear()

        XCTAssertEqual(FileManager.default.fileExists(atPath: report.path), true)
        XCTAssertEqual(FileManager.default.fileExists(atPath: cache.path), false)
        try? FileManager.default.removeItem(at: folder)
    }

    func test_clearIfNeeded_whenVersionIsNew_shouldKeepUnsentWork() {
        UserDefaults.standard.set(-1, forKey: "lastDeletedAt")
        let folder = UnsentWorkFolder.shared.root.appendingPathComponent("CacheManagerTests")
        let unsentWork = write("some work", in: folder)
        let otherFile = write("some text", in: URL.Directories.applicationSupport.appendingPathComponent("CacheManagerTests"))
        // A database that could not move
        let oldDatabase = URL.Directories.caches.appendingPathComponent(UnsentWorkFolder.databaseParts[0])
        try? "some database".write(to: oldDatabase, atomically: true, encoding: .utf8)

        CacheManager.clearIfNeeded()

        XCTAssertEqual(FileManager.default.fileExists(atPath: unsentWork.path), true)
        XCTAssertEqual(FileManager.default.fileExists(atPath: oldDatabase.path), true)
        XCTAssertEqual(FileManager.default.fileExists(atPath: otherFile.path), false)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: oldDatabase)
    }

    /// Older versions had the database in the caches, and the first start of a new version empties them.
    func test_clear_shouldMoveTheOldDatabaseBeforeItEmptiesTheCaches() throws {
        let folder = UnsentWorkFolder(
            root: UnsentWorkFolder.shared.root.appendingPathComponent("CacheManagerTests", isDirectory: true),
            oldDatabaseFolder: URL.Directories.caches,
            oldUploads: workingDirectory.appendingPathComponent("tmp/uploads", isDirectory: true)
        )
        defer { try? FileManager.default.removeItem(at: folder.root) }
        for part in UnsentWorkFolder.databaseParts {
            try part.write(to: URL.Directories.caches.appendingPathComponent(part), atomically: true, encoding: .utf8)
        }
        let cache = write("some cache", in: URL.Directories.caches)

        CacheManager.clear { _ = folder.prepareDatabase() }

        for part in UnsentWorkFolder.databaseParts {
            let newURL = folder.database.deletingLastPathComponent().appendingPathComponent(part)
            XCTAssertEqual(try? String(contentsOf: newURL, encoding: .utf8), part)
        }
        XCTAssertEqual(FileManager.default.fileExists(atPath: cache.path), false)
    }

    func test_clear_shouldKeepSettingsAndUnsentReports() {
        let report = write("some report", in: URL.Directories.library.appendingPathComponent("FaultReports/CacheManagerTests"))
        let setting = write("some setting", in: URL.Directories.library.appendingPathComponent("Preferences/CacheManagerTests"))
        let otherFile = write("some text", in: URL.Directories.library.appendingPathComponent("CacheManagerTests"))

        CacheManager.clear()

        XCTAssertEqual(FileManager.default.fileExists(atPath: report.path), true)
        XCTAssertEqual(FileManager.default.fileExists(atPath: setting.path), true)
        XCTAssertEqual(FileManager.default.fileExists(atPath: otherFile.path), false)
        try? FileManager.default.removeItem(at: report.deletingLastPathComponent())
        try? FileManager.default.removeItem(at: setting.deletingLastPathComponent())
    }

    func testClearRNAsyncStorage() {
        let asyncStorage = URL.Directories.documents.appendingPathComponent("RCTAsyncLocalStorage_V1")
        try? FileManager.default.createDirectory(at: asyncStorage, withIntermediateDirectories: true)
        try! """
            { "speed-grader-tutorial": "preserved", "something-else": "removed" }
        """.data(using: .utf8)?.write(to: rnManifestURL)
        let extra = write("extra", in: asyncStorage)
        CacheManager.clearRNAsyncStorage()
        let json = (try? Data(contentsOf: rnManifestURL)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        XCTAssertFalse(FileManager.default.fileExists(atPath: extra.path))
        XCTAssertEqual(json?["speed-grader-tutorial"] as? String, "preserved")
        XCTAssertNil(json?["something-else"])
    }
}
