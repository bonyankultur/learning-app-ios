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

final class SharedHandInReceiverTests: CoreTestCase {

    private var testee: SharedHandInReceiver!
    private var accounts: SharedHandInAccounts!
    private var openedAccounts: [LoginSession] = []
    private var assemblies: [(assembly: FileSubmissionAssembly, container: NSPersistentContainer, api: API)] = []
    private var isUploading = false
    private var finderTimes: LostHandInFinder.Times?
    private var shareDate: Date?
    private var completionCount = 0
    private var targetCount = 0
    private var subscriptions = Set<AnyCancellable>()

    private let account = LoginSession.make(accessToken: "some token", userID: "some user of the receiver test")
    private var accountFolder: URL { URL.Directories.documents.appendingPathComponent(account.uniqueID, isDirectory: true) }

    override func setUp() {
        super.setUp()
        try? FileManager.default.removeItem(at: accountFolder)
        openedAccounts = []
        assemblies = []
        isUploading = false
        finderTimes = nil
        shareDate = nil
        targetCount = 0
        completionCount = 0
        accounts = SharedHandInAccounts(
            databaseURL: { URL.Directories.databaseURL(appGroup: nil, session: $0) },
            openDatabase: { [unowned self] session in
                openedAccounts.append(session)
                return .create(appGroup: nil, session: session)
            },
            makeAssembly: { [unowned self] container, api, completion in
                let assembly = FileSubmissionAssembly.makeShareExtensionAssembly(
                    container: container,
                    api: api,
                    sessionConfigurationProtocolClasses: [URLProtocolSilentMock.self],
                    backgroundSessionCompletion: completion
                )
                if isUploading { assembly.backgroundURLSessionProvider.session.dataTask(with: URLRequest(url: .make())).resume() }
                assemblies.append((assembly, container, api))
                return assembly
            }
        )
        testee = makeTestee(idleTime: 0.2)
    }

    override func tearDown() {
        assemblies.forEach { $0.assembly.backgroundURLSessionProvider.session.invalidateAndCancel() }
        assemblies = []
        subscriptions.removeAll()
        testee = nil
        accounts = nil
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
        let fileID = try makeHandIn(in: makeDatabase())

        testee.systemHasAnswer { [unowned self] in completionCount += 1 }

        XCTAssertEqual(openedAccounts, [account])
        let opened = try XCTUnwrap(assemblies.first)
        XCTAssertEqual(opened.api.loginSession, account)
        XCTAssertEqual(environment.currentSession, nil)

        // WHEN the answer comes
        try answer(fileID, through: opened.assembly)
        try finishEvents(of: opened.assembly)
        waitUntil(5) { completionCount == 1 }

        // THEN the hand-in knows it
        XCTAssertEqual(savedFileIDs(in: opened.container), ["some id of the server"])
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

    func test_systemHasAnswer_whenTheAccountIsOpen_shouldUseItsDatabase() throws {
        isUploading = true
        testee.systemHasAnswer { [unowned self] in completionCount += 1 }
        try finishEvents(of: XCTUnwrap(assemblies.first).assembly)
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

        XCTAssertEqual(assemblies.map { $0.assembly.backgroundURLSessionProvider.findObserversCache != nil }, [true, false])
        XCTAssertEqual(completionCount, 0)
    }

    func test_connection_shouldCloseWhenNothingIsLeftAndOpenAgain() {
        // WHEN nothing is on its way
        testee.accountDidOpen()
        waitUntil(5) { assemblies.first?.assembly.backgroundURLSessionProvider.isOpen == false }
        drainMainQueue()
        // THEN
        XCTAssertEqual(assemblies.first?.assembly.backgroundURLSessionProvider.isOpen, false)

        // WHEN an upload runs at the next opening
        isUploading = true
        testee.accountDidOpen()
        RunLoop.main.run(until: Date() + 0.5)
        // THEN
        XCTAssertEqual(assemblies.map { $0.assembly.backgroundURLSessionProvider.isOpen }, [false, true])
    }

    func test_accountDidOpen_whenAnAnswerWasLost_shouldFindItBeforeTheConnectionCloses() throws {
        // WHEN the hand-in is on its way, and iOS knows nothing of it
        try openAccountWithAHandInOnItsWay()
        finderTimes = .init(uploads: 1)
        testee.accountDidOpen()
        let provider = try XCTUnwrap(assemblies.first).assembly.backgroundURLSessionProvider
        XCTAssertEqual(provider.isOpen, true)
        // THEN the share sheet can have the connection during the wait
        waitUntil(5) { !provider.isOpen }
        XCTAssertEqual(provider.isOpen, false)
        XCTAssertEqual(notificationCenter.requests.count, 0)

        // THEN
        waitUntil(5) { !notificationCenter.requests.isEmpty }
        XCTAssertEqual(notificationCenter.requests.map(\.content.title), ["Not handed in"])
        waitUntil(5) { !provider.isOpen }
        XCTAssertEqual(provider.isOpen, false)
        XCTAssertEqual(assemblies.count, 1)
    }

    /// iOS gives the connection to one process at a time, and a share fails while the app has it.
    func test_connection_whenNothingIsOnItsWay_shouldCloseAtOnce() throws {
        testee = makeTestee(idleTime: 60)
        finderTimes = .init()

        testee.accountDidOpen()

        let provider = try XCTUnwrap(assemblies.first).assembly.backgroundURLSessionProvider
        waitUntil(5) { !provider.isOpen }
        XCTAssertEqual(provider.isOpen, false)
    }

    /// The usual case: the person shares, and opens the app some minutes later. iOS gives the answer in the first seconds.
    func test_connection_whenANewHandInIsOnItsWay_shouldStayForTheWholeTime() throws {
        testee = makeTestee(idleTime: 1.5)
        try openAccountWithAHandInOnItsWay()
        finderTimes = .init()
        shareDate = Date() - 600

        // WHEN the finder has nothing to look for, and the person leaves the app
        testee.accountDidOpen()
        let provider = try XCTUnwrap(assemblies.first).assembly.backgroundURLSessionProvider
        RunLoop.main.run(until: Date() + 0.5)
        XCTAssertEqual(provider.isOpen, true)
        testee.appDidLeaveFront()
        RunLoop.main.run(until: Date() + 0.5)
        // THEN
        XCTAssertEqual(provider.isOpen, true)

        waitUntil(5) { !provider.isOpen }
        XCTAssertEqual(provider.isOpen, false)
    }

    func test_connection_whenAnotherAccountCanHaveShared_shouldStayForTheWholeTime() throws {
        testee = makeTestee(idleTime: 1.5)
        finderTimes = .init()
        LoginSession.add(account)

        // WHEN nothing of the open account is on its way
        testee.accountDidOpen()
        let provider = try XCTUnwrap(assemblies.first).assembly.backgroundURLSessionProvider
        RunLoop.main.run(until: Date() + 0.8)
        // THEN
        XCTAssertEqual(provider.isOpen, true)

        waitUntil(5) { !provider.isOpen }
        XCTAssertEqual(provider.isOpen, false)
    }

    func test_systemHasAnswer_whileTheConnectionCloses_shouldConnectAgain() throws {
        isUploading = false
        testee = makeTestee(idleTime: 60)
        LoginSession.add(account)
        testee.accountDidOpen()
        let assembly = try XCTUnwrap(assemblies.first).assembly
        let oldSession = assembly.backgroundURLSessionProvider.session

        // WHEN
        oldSession.finishTasksAndInvalidate()
        testee.systemHasAnswer { [unowned self] in completionCount += 1 }
        waitUntil(5) { assembly.backgroundURLSessionProvider.isOpen && assembly.backgroundURLSessionProvider.session !== oldSession }
        // THEN
        XCTAssertNotEqual(assembly.backgroundURLSessionProvider.session, oldSession)
        XCTAssertEqual(completionCount, 0)

        try finishEvents(of: assembly)
        waitUntil(5) { completionCount == 1 }
        XCTAssertEqual(completionCount, 1)
    }

    /// The share sheet has the connection, and many tries in a row help nobody.
    func test_systemHasAnswer_whenIOSRefusesTheConnection_shouldWaitBeforeTheNextTry() throws {
        testee = makeTestee(idleTime: 60, timeAfterRefusal: 0.8)
        testee.systemHasAnswer { [unowned self] in completionCount += 1 }
        let provider = try XCTUnwrap(assemblies.first).assembly.backgroundURLSessionProvider
        let oldSession = provider.session
        defer { oldSession.invalidateAndCancel() }

        // WHEN
        provider.urlSession(oldSession, didBecomeInvalidWithError: URLError(.backgroundSessionInUseByAnotherProcess))
        RunLoop.main.run(until: Date() + 0.3)
        // THEN
        XCTAssertEqual(provider.isOpen, false)

        waitUntil(5) { provider.isOpen }
        XCTAssertEqual(provider.isOpen, true)
        XCTAssertEqual(completionCount, 0)
    }

    // MARK: - Try again

    func test_tryAgain_shouldSendTheFilesAgainThroughTheConnection() throws {
        let handIn = try makeFailedHandIn(in: databaseClient)
        try mockServerForANewTry()
        isUploading = true
        var results: [SharedHandInTry] = []

        // WHEN two pages ask, because the first one was made anew in the meantime
        testee.tryAgain(handIn.objectID) { results.append($0) }
        testee.tryAgain(handIn.objectID) { results.append($0) }
        XCTAssertEqual(accounts.sessionCompletion.isBusy, true)
        waitUntil(5) { !results.isEmpty }
        drainMainQueue()

        // THEN both hear it, and it goes out once
        XCTAssertEqual(results, [.started, .started])
        XCTAssertEqual(targetCount, 1)
        XCTAssertEqual(handIn.files.first?.uploadError, nil)
        XCTAssertEqual(handIn.state == .failedUpload, false)
        XCTAssertEqual(accounts.sessionCompletion.isBusy, false)
        XCTAssertEqual(assemblies.first?.assembly.backgroundURLSessionProvider.isOpen, true)
    }

    /// The download at night opens the account once more, and the open page keeps its old object for the same database.
    func test_tryAgain_whenTheAccountWasOpenedOnceMore_shouldFindTheHandInOfTheOldPage() throws {
        let pageDatabase = makeDatabase()
        let handIn = try makeFailedHandIn(in: pageDatabase.viewContext)
        environment.database = pageDatabase
        environment.currentSession = account
        LoginSession.add(account.bumpLastUsedAt())
        testee.accountDidOpen()
        environment.database = makeDatabase()
        try mockServerForANewTry()
        isUploading = true
        var results: [SharedHandInTry] = []

        testee.tryAgain(handIn.objectID) { results.append($0) }
        waitUntil(5) { !results.isEmpty }

        XCTAssertEqual(results, [.started])
        XCTAssertEqual(assemblies.last?.container === environment.database, true)
        let context = environment.database.newBackgroundContext()
        let errors = context.performAndWait { (context.fetch() as [FileUploadItem]).map(\.uploadError) }
        XCTAssertEqual(errors, [nil])
    }

    // MARK: - Moment of the completion

    func test_completion_whenAHandInHasTwoFiles_shouldComeAfterTheSecondOne() throws {
        LoginSession.add(account.bumpLastUsedAt())
        environment.currentSession = nil
        isUploading = true
        let fileIDs = try makeHandIn(in: makeDatabase(), fileCount: 2)
        mockHandIn(fileIDs: ["some id of the server", "some id of the server"]) { _ in }
        testee.systemHasAnswer { [unowned self] in completionCount += 1 }
        let assembly = try XCTUnwrap(assemblies.first).assembly

        // WHEN the first one has ended
        try answer(fileIDs[0], through: assembly)
        RunLoop.main.run(until: Date() + 0.5)
        // THEN
        XCTAssertEqual(completionCount, 0)

        // WHEN the second one has ended
        try answer(fileIDs[1], through: assembly)
        try finishEvents(of: assembly)
        waitUntil(5) { completionCount == 1 }
        // THEN the work is handed in
        XCTAssertEqual(completionCount, 1)
        XCTAssertEqual(isHandedIn(in: assemblies.first?.container), true)
    }

    func test_completion_whenNoDatabaseKnowsTheFile_shouldStillCome() throws {
        isUploading = true
        testee.systemHasAnswer { [unowned self] in completionCount += 1 }
        let assembly = try XCTUnwrap(assemblies.first).assembly

        try answer(XCTUnwrap(URL(string: "x-coredata://some-other-database/FileUploadItem/p1")), through: assembly)
        try finishEvents(of: assembly)
        waitUntil(5) { completionCount == 1 }

        XCTAssertEqual(completionCount, 1)
    }

    // MARK: - Another account

    func test_answer_whenAnotherAccountIsOpen_shouldFinishTheHandInOfTheAccountThatHasShared() throws {
        // WHEN one account shares a file, and another one opens
        LoginSession.add(account)
        let fileID = try makeHandIn(in: makeDatabase())
        isUploading = true
        testee.accountDidOpen()
        XCTAssertEqual(openedAccounts, [])
        var logins: [String?] = []
        mockHandIn { logins.append($0.value(forHTTPHeaderField: HttpHeader.authorization)) }
        var pagesHaveHeard = false
        NotificationCenter.default.publisher(for: UploadManager.AssignmentSubmittedNotification)
            .sink { _ in pagesHaveHeard = true }
            .store(in: &subscriptions)

        // WHEN the upload ends
        try answer(fileID, through: XCTUnwrap(assemblies.first).assembly)
        waitUntil(10) { isHandedIn(in: assemblies.last?.container) }
        drainMainQueue()

        // THEN the first one has handed in, with its own login
        XCTAssertEqual(openedAccounts, [account])
        XCTAssertEqual(isHandedIn(in: assemblies.last?.container), true)
        XCTAssertEqual(savedFileIDs(in: assemblies.last?.container), ["some id of the server"])
        XCTAssertEqual(logins, ["Bearer some token"])
        // THEN the open one has nothing of it
        XCTAssertEqual(assemblies.first?.container === environment.database, true)
        XCTAssertEqual(savedFileIDs(in: environment.database), [])
        XCTAssertEqual(databaseClient.fetch() as [FileSubmission], [])
        XCTAssertEqual(databaseClient.fetch() as [Submission], [])
        XCTAssertEqual(pagesHaveHeard, false)
    }

    func test_answer_whenTheAccountOpensDuringTheUpload_shouldGoThroughTheDatabaseOfThePages() throws {
        // WHEN iOS has started the app, and then the person opens it
        LoginSession.add(account.bumpLastUsedAt())
        environment.currentSession = nil
        isUploading = true
        let fileID = try makeHandIn(in: makeDatabase())
        testee.systemHasAnswer { [unowned self] in completionCount += 1 }
        environment.database = .create(appGroup: nil, session: account)
        environment.currentSession = account
        testee.accountDidOpen()
        try answer(fileID, through: XCTUnwrap(assemblies.first).assembly)
        try finishEvents(of: XCTUnwrap(assemblies.first).assembly)
        waitUntil(5) { completionCount == 1 }

        // THEN
        XCTAssertEqual(assemblies.count, 2)
        XCTAssertEqual(savedFileIDs(in: environment.database), ["some id of the server"])
        XCTAssertEqual(completionCount, 1)
    }

    func test_answer_whenTheAccountHasLoggedOut_shouldGoNowhere() throws {
        LoginSession.add(account)
        let fileID = try makeHandIn(in: makeDatabase())
        isUploading = true
        testee.accountDidOpen()
        try answer(fileID, through: XCTUnwrap(assemblies.first).assembly, isComplete: false)
        XCTAssertEqual(openedAccounts, [account])

        LoginSession.remove(account)
        testee.accountDidClose(account)
        try answer(fileID, through: XCTUnwrap(assemblies.first).assembly)
        drainMainQueue()

        XCTAssertEqual(openedAccounts, [account])
        XCTAssertEqual(savedFileIDs(in: assemblies.last?.container), [nil])
        XCTAssertEqual(savedFileIDs(in: environment.database), [])
    }

    // MARK: - Private helpers

    private func writeBrokenDatabase() throws {
        let database = URL.Directories.databaseURL(appGroup: nil, session: account)
        try FileManager.default.createDirectory(at: database.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "no database".write(to: database, atomically: true, encoding: .utf8)
    }

    private func makeFailedHandIn(in context: NSManagedObjectContext) throws -> FileSubmission {
        let file = workingDirectory.appendingPathComponent("name.txt")
        try "some text".write(to: file, atomically: true, encoding: .utf8)
        let handIn: FileSubmission = context.insert()
        handIn.courseID = "1"
        handIn.assignmentID = "2"
        handIn.assignmentName = "some name"
        let item: FileUploadItem = context.insert()
        item.localFileURL = file
        item.uploadError = "some error"
        item.fileSubmission = handIn
        try context.save()
        return handIn
    }

    /// The upload itself has no end.
    private func mockServerForANewTry() throws {
        api.mock(GetAssignmentRequest(courseID: "1", assignmentID: "2", include: [.submission, .can_submit]), value: .make(id: "2"))
        let body = PostFileUploadTargetRequest.Body(name: "name.txt", on_duplicate: .rename, parent_folder_path: nil, size: 9)
        let target = FileUploadTarget(upload_url: try XCTUnwrap(URL(string: "https://some-school.example/upload")), upload_params: [:])
        api.mock(PostFileUploadTargetRequest(context: .submission(courseID: "1", assignmentID: "2", comment: nil), body: body)) { [unowned self] _ in
            targetCount += 1
            return (target, nil, nil)
        }
        api.mock(url: try XCTUnwrap(URL(string: "https://some-school.example/upload?no_verifiers=1")), method: .post).suspend()
    }

    private func makeTestee(idleTime: TimeInterval, timeAfterRefusal: TimeInterval = 0) -> SharedHandInReceiver {
        .init(env: environment, accounts: accounts, idleTime: idleTime, timeAfterRefusal: timeAfterRefusal, makeFinder: { [unowned self] account, database, api in
            guard let finderTimes else { return nil }
            return .init(
                account: account,
                database: database,
                api: api,
                times: finderTimes,
                shareDate: { [unowned self] _ in shareDate },
                localNotifications: LocalNotificationsInteractor(notificationCenter: notificationCenter)
            )
        })
    }

    private func openAccountWithAHandInOnItsWay() throws {
        _ = try makeHandIn(in: makeDatabase(), fileCount: 1)
        environment.database = makeDatabase()
        environment.currentSession = account
        LoginSession.add(account.bumpLastUsedAt())
    }

    private func makeDatabase() -> NSPersistentContainer { .create(appGroup: nil, session: account) }

    private func finishEvents(of assembly: FileSubmissionAssembly) throws {
        let session = assembly.backgroundURLSessionProvider.session
        try XCTUnwrap(session.delegate).urlSessionDidFinishEvents?(forBackgroundURLSession: session)
    }

    private func mockHandIn(fileIDs: [String] = ["some id of the server"], _ didSend: @escaping (URLRequest) -> Void) {
        let body = CreateSubmissionRequest.Body.Submission(
            text_comment: nil,
            group_comment: nil,
            submission_type: .online_upload,
            file_ids: fileIDs
        )
        api.mock(CreateSubmissionRequest(context: .course("1"), assignmentID: "2", body: .init(submission: body))) { request in
            didSend(request)
            return (.make(), nil, nil)
        }
    }

    /// - parameters:
    ///   - isComplete: False if only the progress of the upload comes.
    private func answer(_ fileID: URL, through assembly: FileSubmissionAssembly, isComplete: Bool = true) throws {
        let session = assembly.backgroundURLSessionProvider.session
        let delegate = try XCTUnwrap(session.delegate as? URLSessionDataDelegate)
        let task = session.dataTask(with: .make())
        task.taskID = fileID.absoluteString
        guard isComplete else {
            delegate.urlSession?(session, task: task, didSendBodyData: 1, totalBytesSent: 2, totalBytesExpectedToSend: 42)
            return
        }
        try delegate.urlSession?(session, dataTask: task, didReceive: encodedFile(id: "some id of the server"))
        delegate.urlSession?(session, task: task, didCompleteWithError: nil)
    }

    private func savedFileIDs(in container: NSPersistentContainer?) -> [String?] {
        guard let context = container?.newBackgroundContext() else { return [] }
        return context.performAndWait { (context.fetch() as [FileUploadItem]).map(\.apiID) }
    }

    private func isHandedIn(in container: NSPersistentContainer?) -> Bool {
        guard let context = container?.newBackgroundContext() else { return false }
        return context.performAndWait { (context.fetch() as [FileSubmission]).first?.isSubmitted == true }
    }

    /// As from the share sheet.
    /// - returns: The name of the upload.
    private func makeHandIn(in container: NSPersistentContainer) throws -> URL {
        try XCTUnwrap(makeHandIn(in: container, fileCount: 1).first)
    }

    private func makeHandIn(in container: NSPersistentContainer, fileCount: Int) throws -> [URL] {
        let context = container.viewContext
        let handIn: FileSubmission = context.insert()
        handIn.courseID = "1"
        handIn.assignmentID = "2"
        handIn.assignmentName = "some name"
        let items = (1...fileCount).map { number in
            let item: FileUploadItem = context.insert()
            item.localFileURL = URL(fileURLWithPath: "/some/share-submit/folder \(number)/name.txt")
            item.fileSubmission = handIn
            return item
        }
        try context.save()
        let ids = items.map { $0.objectID.uriRepresentation() }
        let coordinator = container.persistentStoreCoordinator
        try coordinator.persistentStores.forEach { try coordinator.remove($0) }
        return ids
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
