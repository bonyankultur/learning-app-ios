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
import XCTest

final class LostOfflineFoldersTests: CoreTestCase {

    private static let testData = (
        parent: LoginSession.make(baseURL: URL(string: "https://school.example.com") ?? .make(), userID: "7"),
        other: LoginSession.make(baseURL: URL(string: "https://school.example.com") ?? .make(), userID: "77"),
        lost: LoginSession.make(baseURL: URL(string: "https://school.example.com") ?? .make(), userID: "8")
    )
    private lazy var testData = Self.testData

    private var defaults: UserDefaults!
    private let queue = DispatchQueue(label: "LostOfflineFoldersTests")
    private let suiteName = "LostOfflineFoldersTests"
    private var roots: [URL] {
        ["app", "shared"].map { workingDirectory.appendingPathComponent("LostOfflineFoldersTests/\($0)", isDirectory: true) }
    }

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        roots.forEach { try? FileManager.default.removeItem(at: $0) }
        super.tearDown()
    }

    // MARK: - Who stays

    func test_deleteOnce_shouldDeleteOnlyThePeopleWhoAreNotSaved() throws {
        try [testData.parent, testData.other, testData.lost].forEach(makeFolders)

        deleteOnce(saved: [testData.parent, testData.other])

        XCTAssertEqual(hasFiles(testData.parent), [true, true])
        XCTAssertEqual(hasFiles(testData.other), [true, true])
        XCTAssertEqual(hasFiles(testData.lost), [false, false])
    }

    func test_deleteOnce_whenAnAccountMustLogInAgain_shouldKeepIt() throws {
        let session = LoginSession(baseURL: testData.parent.baseURL, userID: "7", userName: "name 1", needsLogin: true)
        try makeFolders(of: session)

        deleteOnce(saved: [session])

        XCTAssertEqual(hasFiles(session), [true, true])
    }

    func test_deleteOnce_whenAChildsViewIsSaved_shouldKeepItAndItsParent() throws {
        let childView = testData.parent.childView(of: .make(id: "42"))
        let lostView = testData.parent.childView(of: .make(id: "43"))
        try [testData.parent, childView, lostView, testData.lost].forEach(makeFolders)

        // Only the view is in the list
        deleteOnce(saved: [childView])

        XCTAssertEqual(hasFiles(childView), [true, true])
        XCTAssertEqual(hasFiles(testData.parent), [true, true])
        XCTAssertEqual(hasFiles(lostView), [false, false])
        XCTAssertEqual(hasFiles(testData.lost), [false, false])
    }

    func test_deleteOnce_whenNobodyIsLoggedIn_shouldDeleteAll() throws {
        try makeFolders(of: testData.lost)

        deleteOnce(saved: [])

        XCTAssertEqual(hasFiles(testData.lost), [false, false])
    }

    func test_deleteOnce_shouldLeaveEverythingElse() throws {
        try makeFolders(of: testData.lost)
        let others = [
            roots[0].appendingPathComponent("\(testData.lost.uniqueID)/some file.txt"),
            roots[0].appendingPathComponent("some folder/some file.txt"),
            roots[0].appendingPathComponent("some file.txt")
        ]
        try others.forEach(write)

        deleteOnce(saved: [])

        XCTAssertEqual(others.map(exists), [true, true, true])
        XCTAssertEqual(hasFiles(testData.lost), [false, false])
    }

    // MARK: - When

    func test_deleteOnce_whenTheListCannotBeRead_shouldDeleteNothingAndTryAtTheNextStart() throws {
        try makeFolders(of: testData.lost)

        // WHEN
        deleteOnce(saved: nil)
        // THEN
        XCTAssertEqual(hasFiles(testData.lost), [true, true])

        // WHEN
        deleteOnce(saved: [])
        // THEN
        XCTAssertEqual(hasFiles(testData.lost), [false, false])
    }

    func test_deleteOnce_atTheSecondStart_shouldDoNothing() throws {
        deleteOnce(saved: [])
        try makeFolders(of: testData.lost)

        deleteOnce(saved: [])

        XCTAssertEqual(hasFiles(testData.lost), [true, true])
    }

    func test_deleteOnce_whenTheAppHasEndedInTheMiddle_shouldGoOn() throws {
        let old = roots[0].appendingPathComponent("DeletedOffline/some id/some file.txt")
        try write(old)

        deleteOnce(saved: [testData.parent])

        XCTAssertEqual(exists(roots[0].appendingPathComponent("DeletedOffline")), false)
    }

    func test_deleteOnce_shouldMoveTheFoldersBeforeAnybodyCanLogIn() throws {
        try makeFolders(of: testData.lost)

        // WHEN the deletion has not started yet
        queue.suspend()
        makeTestee(saved: []).deleteOnce()
        // THEN a new login finds nothing old, and its files are safe
        XCTAssertEqual(hasFiles(testData.lost), [false, false])
        try makeFolders(of: testData.lost)
        queue.resume()
        queue.sync {}
        XCTAssertEqual(hasFiles(testData.lost), [true, true])
    }

    // MARK: - List of accounts

    func test_savedSessions_shouldKnowAnEmptyListFromOneThatCannotBeRead() {
        let keychain = Keychain(serviceName: "LostOfflineFoldersTests")
        addTeardownBlock { LoginSession.clearAll(in: keychain) }
        LoginSession.clearAll(in: keychain)

        // WHEN there is nothing, as before the first unlock
        XCTAssertEqual(LoginSession.savedSessions(in: keychain), nil)

        // WHEN the last person has logged out
        LoginSession.add(testData.parent, to: keychain)
        XCTAssertEqual(LoginSession.savedSessions(in: keychain), [testData.parent])
        LoginSession.remove(testData.parent, from: keychain)
        XCTAssertEqual(LoginSession.savedSessions(in: keychain), [])

        // WHEN one of the two lists has another form
        keychain.setData(Data("some data".utf8), for: LoginSession.Key.fakeStudents.rawValue)
        XCTAssertEqual(LoginSession.savedSessions(in: keychain), nil)
        keychain.removeData(for: LoginSession.Key.fakeStudents.rawValue)
        keychain.setData(Data("some data".utf8), for: LoginSession.Key.users.rawValue)
        XCTAssertEqual(LoginSession.savedSessions(in: keychain), nil)
    }

    // MARK: - Private helpers

    private func makeTestee(saved: Set<LoginSession>?) -> LostOfflineFolders {
        .init(roots: roots, defaults: defaults, savedSessions: { saved }, queue: queue)
    }

    private func deleteOnce(saved: Set<LoginSession>?) {
        makeTestee(saved: saved).deleteOnce()
        queue.sync {}
    }

    private func files(of session: LoginSession) -> [URL] {
        roots.map { $0.appendingPathComponent("\(session.uniqueID)/Offline/some folder/some file.txt") }
    }

    private func makeFolders(of session: LoginSession) throws {
        try files(of: session).forEach(write)
    }

    private func hasFiles(_ session: LoginSession) -> [Bool] {
        files(of: session).map(exists)
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    private func write(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("some data".utf8).write(to: url)
    }
}
