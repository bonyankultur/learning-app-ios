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

final class SharedHandInReceiverTests: CoreTestCase {

    private var testee: SharedHandInReceiver!
    private var openedAccounts: [LoginSession] = []
    private var assemblies: [(assembly: FileSubmissionAssembly, container: NSPersistentContainer, api: API)] = []
    private var isUploading = false
    private var completionCount = 0

    private let account = LoginSession.make(userID: "some user of the receiver test")
    private var accountFolder: URL { URL.Directories.documents.appendingPathComponent(account.uniqueID, isDirectory: true) }

    override func setUp() {
        super.setUp()
        try? FileManager.default.removeItem(at: accountFolder)
        openedAccounts = []
        assemblies = []
        isUploading = false
        completionCount = 0
        testee = .init(
            env: environment,
            openDatabase: { [unowned self] session in
                openedAccounts.append(session)
                return .create(appGroup: nil, session: session)
            },
            makeAssembly: { [unowned self] container, api in
                let assembly = FileSubmissionAssembly.makeShareExtensionAssembly(
                    container: container,
                    api: api,
                    sessionConfigurationProtocolClasses: [URLProtocolSilentMock.self]
                )
                if isUploading { assembly.backgroundURLSessionProvider.session.dataTask(with: URLRequest(url: .make())).resume() }
                assemblies.append((assembly, container, api))
                return assembly
            }
        )
    }

    override func tearDown() {
        assemblies.forEach { $0.assembly.backgroundURLSessionProvider.session.invalidateAndCancel() }
        assemblies = []
        testee = nil
        try? FileManager.default.removeItem(at: accountFolder)
        super.tearDown()
    }

    // MARK: - Database only in memory

    func test_whenTheDatabaseIsOnlyInMemory_shouldLeaveTheAnswerWithTheSystem() throws {
        try writeBrokenDatabase()
        environment.database = .create(appGroup: nil, session: account, unsentWork: .shared, isExtension: true)
        environment.currentSession = account
        LoginSession.add(account.bumpLastUsedAt())
        XCTAssertEqual(environment.database.isOnlyInMemory, true)

        // WHEN the person opens the app
        testee.accountDidOpen()
        // THEN
        XCTAssertEqual(assemblies.count, 0)

        // WHEN iOS has an answer
        testee.systemHasAnswer { [unowned self] in completionCount += 1 }
        // THEN
        XCTAssertEqual(completionCount, 1)
        XCTAssertEqual(assemblies.count, 0)
    }

    // MARK: - Start in the background

    func test_systemHasAnswer_whenNoAccountIsOpen_shouldGiveItToTheHandIn() throws {
        LoginSession.add(account.bumpLastUsedAt())
        environment.currentSession = nil
        isUploading = true
        let fileID = try makeHandIn()

        testee.systemHasAnswer { [unowned self] in completionCount += 1 }

        XCTAssertEqual(openedAccounts, [account])
        let opened = try XCTUnwrap(assemblies.first)
        XCTAssertEqual(opened.api.loginSession, account)
        XCTAssertEqual(environment.currentSession, nil)

        // WHEN the answer comes
        let session = opened.assembly.backgroundURLSessionProvider.session
        let delegate = try XCTUnwrap(session.delegate as? URLSessionDataDelegate)
        let task = session.dataTask(with: .make())
        task.taskID = fileID.absoluteString
        try delegate.urlSession?(session, dataTask: task, didReceive: encodedFile(id: "some id of the server"))
        delegate.urlSession?(session, task: task, didCompleteWithError: nil)
        waitUntil(5) { completionCount == 1 }

        // THEN the hand-in knows it
        let context = opened.container.newBackgroundContext()
        let ids = context.performAndWait { (context.fetch() as [FileUploadItem]).map(\.apiID) }
        XCTAssertEqual(ids, ["some id of the server"])
        XCTAssertEqual(completionCount, 1)
    }

    /// Before the first unlock of the phone, nobody can read the accounts.
    func test_systemHasAnswer_whenThereIsNoAccount_shouldWait() {
        LoginSession.clearAll()
        environment.currentSession = nil

        testee.systemHasAnswer { [unowned self] in completionCount += 1 }

        XCTAssertEqual(completionCount, 1)
        XCTAssertEqual(assemblies.count, 0)
    }

    // MARK: - Open account

    func test_systemHasAnswer_whenTheAccountIsOpen_shouldUseItsDatabase() {
        testee.systemHasAnswer { [unowned self] in completionCount += 1 }
        waitUntil(5) { completionCount == 1 }

        XCTAssertEqual(openedAccounts, [])
        XCTAssertEqual(assemblies.map { $0.container === environment.database }, [true])
        XCTAssertEqual(completionCount, 1)
    }

    func test_accountDidOpen_whileItsUploadRuns_shouldNotConnectTwice() {
        isUploading = true
        testee.accountDidOpen()
        testee.accountDidOpen()
        testee.systemHasAnswer { [unowned self] in completionCount += 1 }
        XCTAssertEqual(assemblies.count, 1)

        // WHEN the person logs out, the database goes
        testee.accountDidClose(account)
        testee.accountDidOpen()
        XCTAssertEqual(assemblies.count, 1)
        testee.accountDidClose(currentSession)
        testee.accountDidOpen()
        // THEN
        XCTAssertEqual(assemblies.count, 2)
    }

    // MARK: - Private helpers

    private func writeBrokenDatabase() throws {
        let database = URL.Directories.databaseURL(appGroup: nil, session: account)
        try FileManager.default.createDirectory(at: database.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "no database".write(to: database, atomically: true, encoding: .utf8)
    }

    /// As from the share sheet, in the database of the account.
    /// - returns: The name of the upload.
    private func makeHandIn() throws -> URL {
        let container = NSPersistentContainer.create(appGroup: nil, session: account)
        let context = container.viewContext
        let handIn: FileSubmission = context.insert()
        handIn.courseID = "1"
        handIn.assignmentID = "2"
        handIn.assignmentName = "some name"
        let item: FileUploadItem = context.insert()
        item.localFileURL = URL(fileURLWithPath: "/some/share-submit/folder/name.txt")
        item.fileSubmission = handIn
        try context.save()
        let id = item.objectID.uriRepresentation()
        let coordinator = container.persistentStoreCoordinator
        try coordinator.persistentStores.forEach { try coordinator.remove($0) }
        return id
    }

    private func encodedFile(id: String) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(APIFile.make(id: ID(id)))
    }
}

/// Its requests get no answer.
private class URLProtocolSilentMock: URLProtocol {
    override class func canInit(with _: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {}
    override func stopLoading() {}
}
