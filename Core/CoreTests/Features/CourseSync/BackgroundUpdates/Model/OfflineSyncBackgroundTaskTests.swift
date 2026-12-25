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

@testable import Core
import Combine
import TestsFoundation
import XCTest

class OfflineSyncBackgroundTaskTests: CoreTestCase {
    private let mockSyncAccountsCalculator = MockOfflineSyncAccountsInteractor()
    let mockSyncEntry = CourseSyncEntry(name: "",
                                        id: "",
                                        hasFrontPage: false,
                                        tabs: [.init(id: "", name: "", type: .assignments)],
                                        files: [])

    // MARK: - Scheduling Related Tests

    func testSchedulesNextBackgroundSyncWhenFinishedCurrentSync() {
        let mockScheduler = MockSyncScheduler()
        let testee = OfflineSyncBackgroundTask(syncableAccounts: mockSyncAccountsCalculator,
                                               sessions: Set<LoginSession>([.make()]),
                                               syncScheduler: mockScheduler,
                                               networkAvailabilityService: networkAvailabilityMock(.connected(.wifi)))

        // WHEN
        testee.start {}

        // THEN
        XCTAssertTrue(mockScheduler.scheduleNextSyncInvoked)
    }

    func testSchedulesNextBackgroundSyncWhenCancelled() {
        let mockScheduler = MockSyncScheduler()
        let testee = OfflineSyncBackgroundTask(syncableAccounts: mockSyncAccountsCalculator,
                                               sessions: Set<LoginSession>([.make()]),
                                               syncScheduler: mockScheduler,
                                               networkAvailabilityService: networkAvailabilityMock(.connected(.wifi)))

        // WHEN
        testee.cancel()

        // THEN
        XCTAssertTrue(mockScheduler.scheduleNextSyncInvoked)
    }

    func testUpdatesNextSyncDateForSyncCompletedUser() {
        mockSyncAccountsCalculator.accounts = [.make()]
        let mockScheduler = MockSyncScheduler()
        let mockSelectedItems = MockSelectedItemsFactory(mockSyncEntries: Just([mockSyncEntry]).eraseToAnyPublisher())
        let mockSyncInteractor = MockCourseSyncInteractor()
        let testee = OfflineSyncBackgroundTask(syncableAccounts: mockSyncAccountsCalculator,
                                               sessions: Set<LoginSession>([.make()]),
                                               syncScheduler: mockScheduler,
                                               networkAvailabilityService: networkAvailabilityMock(.connected(.wifi)),
                                               selectedItemsInteractorFactory: { _ in
                                                   mockSelectedItems
                                               },
                                               syncInteractorFactory: {
                                                    mockSyncInteractor
                                               })
        let completed = expectation(description: "Sync completed")

        // WHEN
        testee.start { completed.fulfill() }
        mockFinishedDownload()

        // THEN
        waitForExpectations(timeout: 1)
        XCTAssertEqual(mockScheduler.syncNextDateSessionUniqueID, "canvas.instructure.com-1")
    }

    // MARK: -

    func testDownloadsSelectedSyncEntries() {
        mockSyncAccountsCalculator.accounts = [.make()]
        let mockSelectedItems = MockSelectedItemsFactory(mockSyncEntries: Just([mockSyncEntry]).eraseToAnyPublisher())
        let mockSyncInteractor = MockCourseSyncInteractor()
        let testee = OfflineSyncBackgroundTask(syncableAccounts: mockSyncAccountsCalculator,
                                               sessions: Set<LoginSession>([.make()]),
                                               networkAvailabilityService: networkAvailabilityMock(.connected(.wifi)),
                                               selectedItemsInteractorFactory: { _ in
                                                   mockSelectedItems
                                               },
                                               syncInteractorFactory: {
                                                    mockSyncInteractor
                                               })
        let completed = expectation(description: "Sync completed")

        // WHEN
        testee.start { completed.fulfill() }
        mockFinishedDownload()

        // THEN
        XCTAssertNil(mockSelectedItems.receivedCourseID)
        XCTAssertEqual(mockSyncInteractor.receivedEntries, [mockSyncEntry])
        waitForExpectations(timeout: 1)
    }

    /// We simulate that `getCourseSyncEntries` takes a long time so we can interrupt the sync with cancel.
    func testCancelsDownload() {
        mockSyncAccountsCalculator.accounts = [.make()]
        let neverPubliser = PassthroughSubject<[CourseSyncEntry], Never>().eraseToAnyPublisher()
        let mockSelectedItems = MockSelectedItemsFactory(mockSyncEntries: neverPubliser)
        let mockSyncInteractor = MockCourseSyncInteractor()
        let testee = OfflineSyncBackgroundTask(syncableAccounts: mockSyncAccountsCalculator,
                                               sessions: Set<LoginSession>([.make()]),
                                               networkAvailabilityService: networkAvailabilityMock(.connected(.wifi)),
                                               selectedItemsInteractorFactory: { _ in
                                                   mockSelectedItems
                                               },
                                               syncInteractorFactory: {
                                                    mockSyncInteractor
                                               })

        // WHEN
        testee.start {}
        testee.cancel()

        // THEN
        XCTAssertNil(mockSyncInteractor.receivedEntries)
    }

    func testCompletesIfThereAreNoAccountsToSync() {
        let testee = OfflineSyncBackgroundTask(syncableAccounts: mockSyncAccountsCalculator,
                                               sessions: Set<LoginSession>([.make()]))
        let completed = expectation(description: "Task completed")

        // WHEN
        testee.start { completed.fulfill() }

        // THEN
        waitForExpectations(timeout: 5)
    }

    func testIteratesThroughUsersAndRestoresLastLoggedInOneUponFinish() {
        let user1 = LoginSession.make(userID: "1")
        let user2 = LoginSession.make(userID: "2")
        AppEnvironment.shared.userDidLogin(session: user1)
        mockSyncAccountsCalculator.accounts = [user1, user2]
        let mockSelectedItems = MockSelectedItemsFactory(mockSyncEntries: Just([mockSyncEntry]).eraseToAnyPublisher())
        let mockSyncInteractor = MockCourseSyncInteractor()
        let testee = OfflineSyncBackgroundTask(syncableAccounts: mockSyncAccountsCalculator,
                                               sessions: Set<LoginSession>([user1, user2]),
                                               networkAvailabilityService: networkAvailabilityMock(.connected(.wifi)),
                                               selectedItemsInteractorFactory: { _ in
                                                   mockSelectedItems
                                               },
                                               syncInteractorFactory: {
                                                    mockSyncInteractor
                                               })
        let completed = expectation(description: "Sync completed")

        // WHEN
        testee.start { completed.fulfill() }

        // THEN
        waitUntil {
            mockSyncInteractor.downloadContentInvocationCount == 1
        }
        XCTAssertEqual(AppEnvironment.shared.currentSession, user1)
        mockFinishedDownload()
        waitUntil {
            mockSyncInteractor.downloadContentInvocationCount == 2
        }
        XCTAssertEqual(AppEnvironment.shared.currentSession, user2)
        XCTAssertEqual(AppEnvironment.shared.isLoggedInSilently, true)
        mockFinishedDownload()
        XCTAssertEqual(mockSyncInteractor.downloadContentInvocationCount, 2)
        waitForExpectations(timeout: 1)
        XCTAssertEqual(AppEnvironment.shared.currentSession, user1)
        XCTAssertEqual(AppEnvironment.shared.isLoggedInSilently, false)
    }

    func test_cancel_whenNobodyHadOpenedTheApp_shouldLeaveTheLastAccountSilent() {
        let session = LoginSession.make()
        LoginSession.add(session)
        AppEnvironment.shared.currentSession = nil
        mockSyncAccountsCalculator.accounts = [session]
        let mockSelectedItems = MockSelectedItemsFactory(mockSyncEntries: Just([mockSyncEntry]).eraseToAnyPublisher())
        let mockSyncInteractor = MockCourseSyncInteractor()
        let testee = OfflineSyncBackgroundTask(
            syncableAccounts: mockSyncAccountsCalculator,
            sessions: [session],
            networkAvailabilityService: networkAvailabilityMock(.connected(.wifi)),
            selectedItemsInteractorFactory: { _ in mockSelectedItems },
            syncInteractorFactory: { mockSyncInteractor }
        )

        testee.start {}
        waitUntil(10, shouldFail: true) { mockSyncInteractor.downloadContentInvocationCount == 1 }
        testee.cancel()

        XCTAssertEqual(AppEnvironment.shared.currentSession, session)
        XCTAssertEqual(AppEnvironment.shared.isLoggedInSilently, true)
    }

    func test_end_whenPersonHasOpenedTheLastAccountDuringTheDownload_shouldLeaveItOpen() {
        let account = LoginSession.make(accessToken: "old token", userID: "id 1")
        let testee = startDownloadWithoutPerson(lastAccount: account)

        // WHEN the login is renewed after the person has opened the account
        AppEnvironment.shared.userDidLogin(session: account)
        LoginSession.add(.make(accessToken: "new token", userID: "id 1"))
        mockFinishedDownload()
        waitUntil(10, shouldFail: true) { AppEnvironment.shared.currentSession?.accessToken == "new token" }

        // THEN
        XCTAssertEqual(AppEnvironment.shared.currentSession, account)
        XCTAssertEqual(AppEnvironment.shared.isLoggedInSilently, false)
        testee.cancel()
    }

    func test_end_whenPersonHasOpenedAnotherAccountDuringTheDownload_shouldLeaveThisOneOpen() {
        let openedAccount = LoginSession.make(userID: "id 2")
        let testee = startDownloadWithoutPerson(lastAccount: .make(userID: "id 1"))

        // WHEN
        AppEnvironment.shared.userDidLogin(session: openedAccount)
        testee.cancel()
        // THEN
        XCTAssertEqual(AppEnvironment.shared.currentSession, openedAccount)
        XCTAssertEqual(AppEnvironment.shared.isLoggedInSilently, false)

        // WHEN the person leaves the account
        AppEnvironment.shared.userDidLogout(session: openedAccount)
        // THEN
        XCTAssertNil(AppEnvironment.shared.sessionOpenedByPerson)
    }

    func test_cancel_whenDownloadHasJustStartedInTheBackground_shouldNotChangeTheAccountLater() {
        let person = LoginSession.make(userID: "id 1")
        AppEnvironment.shared.userDidLogin(session: person)
        mockSyncAccountsCalculator.accounts = [.make(userID: "id 2")]
        let mockSelectedItems = MockSelectedItemsFactory(mockSyncEntries: Just([mockSyncEntry]).eraseToAnyPublisher())
        let mockSyncInteractor = MockCourseSyncInteractor()
        let testee = OfflineSyncBackgroundTask(
            syncableAccounts: mockSyncAccountsCalculator,
            sessions: [person],
            networkAvailabilityService: networkAvailabilityMock(.connected(.wifi)),
            selectedItemsInteractorFactory: { _ in mockSelectedItems },
            syncInteractorFactory: { mockSyncInteractor }
        )

        // WHEN the system starts it on another thread, and the app stops it at once
        let isStarted = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            testee.start {}
            isStarted.signal()
        }
        isStarted.wait()
        testee.cancel()
        RunLoop.current.run(until: Date() + 0.3)

        // THEN
        XCTAssertEqual(mockSyncInteractor.downloadContentInvocationCount, 0)
        XCTAssertEqual(AppEnvironment.shared.currentSession, person)
        XCTAssertEqual(AppEnvironment.shared.isLoggedInSilently, false)
    }

    func test_end_whenPersonHasLoggedOutDuringTheDownload_shouldNotBringTheAccountBack() {
        let account = LoginSession.make(userID: "id 1")
        let testee = startDownloadWithoutPerson(lastAccount: account)

        AppEnvironment.shared.userDidLogin(session: account)
        LoginSession.remove(account)
        AppEnvironment.shared.userDidLogout(session: account)
        testee.cancel()

        XCTAssertNil(AppEnvironment.shared.currentSession)
        XCTAssertNil(AppEnvironment.shared.sessionOnScreen)
    }

    /// The system has started the app, and nobody has opened it yet.
    private func startDownloadWithoutPerson(lastAccount: LoginSession) -> OfflineSyncBackgroundTask {
        LoginSession.clearAll()
        LoginSession.add(lastAccount)
        AppEnvironment.shared.currentSession = nil
        mockSyncAccountsCalculator.accounts = [lastAccount]
        let mockSelectedItems = MockSelectedItemsFactory(mockSyncEntries: Just([mockSyncEntry]).eraseToAnyPublisher())
        let mockSyncInteractor = MockCourseSyncInteractor()
        let testee = OfflineSyncBackgroundTask(
            syncableAccounts: mockSyncAccountsCalculator,
            sessions: [lastAccount],
            networkAvailabilityService: networkAvailabilityMock(.connected(.wifi)),
            selectedItemsInteractorFactory: { _ in mockSelectedItems },
            syncInteractorFactory: { mockSyncInteractor }
        )
        testee.start {}
        waitUntil(10, shouldFail: true) { mockSyncInteractor.downloadContentInvocationCount == 1 }
        return testee
    }

    func testSkipsSyncIfWifiOnlySelectedButNoWifiAvailable() {
        mockSyncAccountsCalculator.accounts = [.make()]
        let session: LoginSession = .make()
        var sessionDefaults = SessionDefaults(sessionID: session.uniqueID)
        sessionDefaults.isOfflineWifiOnlySyncEnabled = true
        let mockSelectedItems = MockSelectedItemsFactory(mockSyncEntries: Just([mockSyncEntry]).eraseToAnyPublisher())
        let mockSyncInteractor = MockCourseSyncInteractor()
        let testee = OfflineSyncBackgroundTask(syncableAccounts: mockSyncAccountsCalculator,
                                               sessions: Set<LoginSession>([session]),
                                               networkAvailabilityService: networkAvailabilityMock(.connected(.cellular)),
                                               selectedItemsInteractorFactory: { _ in
                                                   mockSelectedItems
                                               },
                                               syncInteractorFactory: {
                                                    mockSyncInteractor
                                               })
        let completed = expectation(description: "Sync completed")

        // WHEN
        testee.start { completed.fulfill() }

        // THEN
        XCTAssertFalse(mockSelectedItems.getCelectedCourseEntriesInvoked)
        XCTAssertNil(mockSyncInteractor.receivedEntries)
        XCTAssertEqual(mockSyncInteractor.downloadContentInvocationCount, 0)
        waitForExpectations(timeout: 1)
    }

    // MARK: - Private Helpers

    private func mockFinishedDownload() {
        NotificationCenter.default.post(name: .OfflineSyncCompleted, object: nil)
    }

    private func networkAvailabilityMock(_ status: NetworkAvailabilityStatus) -> NetworkAvailabilityService {
        let monitor = NWPathMonitorWrapper(start: { _ in () }, cancel: {})
        let networkAvailabilityService = NetworkAvailabilityServiceLive(monitor: monitor)
        let path: NWPathWrapper

        switch status {
        case .connected(let connectionType):
            path = NWPathWrapper(status: .satisfied, isExpensive: connectionType == .cellular ? true : false)
        case .disconnected:
            path = NWPathWrapper(status: .unsatisfied, isExpensive: false)
        }
        monitor.updateHandler?(path)
        return networkAvailabilityService
    }
}

private class MockOfflineSyncAccountsInteractor: OfflineSyncAccountsInteractor {
    var accounts: [LoginSession] = []

    override func calculate(_ sessions: [LoginSession], date: Date) -> [LoginSession] {
        accounts
    }
}

private class MockSelectedItemsFactory: CourseSyncSelectorInteractorMock {
    var mockSyncEntries: AnyPublisher<[CourseSyncEntry], Never>
    private(set) var receivedCourseID: String?
    private(set) var getCelectedCourseEntriesInvoked = false

    init(mockSyncEntries: AnyPublisher<[CourseSyncEntry], Never>) {
        self.mockSyncEntries = mockSyncEntries
        super.init(courseID: "",
                   courseSyncListInteractor: CourseSyncListInteractorMock(),
                   sessionDefaults: .fallback)
    }

    required init(courseID: String? = nil,
                  courseSyncListInteractor: CourseSyncListInteractor,
                  sessionDefaults: SessionDefaults) {
        self.mockSyncEntries = Empty<[CourseSyncEntry], Never>().eraseToAnyPublisher()
        super.init(courseID: "",
                   courseSyncListInteractor: CourseSyncListInteractorMock(),
                   sessionDefaults: .fallback)
    }

    override func getCourseSyncEntries() -> AnyPublisher<[Core.CourseSyncEntry], Error> {
        Just([]).setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    override func getSelectedCourseEntries() -> AnyPublisher<[Core.CourseSyncEntry], Never> {
        getCelectedCourseEntriesInvoked = true
        return mockSyncEntries
    }
}

private class MockCourseSyncInteractor: CourseSyncInteractor {
    private(set) var isCancelCalled = false
    private(set) var receivedEntries: [CourseSyncEntry]?
    private(set) var downloadContentInvocationCount = 0
    private(set) var receivedCoursesToClean: [String]?
    private(set) var cleanContentInvocationCount = 0

    func downloadContent(for entries: [CourseSyncEntry]) -> AnyPublisher<[Core.CourseSyncEntry], Never> {
        receivedEntries = entries
        downloadContentInvocationCount += 1
        return Just([]).eraseToAnyPublisher()
    }

    func cleanContent(for courseIds: [CourseSyncID]) -> AnyPublisher<Void, Never> {
        receivedCoursesToClean = courseIds.map({ $0.value })
        cleanContentInvocationCount += 1
        return Just(()).eraseToAnyPublisher()
    }

    func cancel() {
        isCancelCalled = true
    }
}

private class MockSyncScheduler: OfflineSyncScheduleInteractor {
    private(set) var scheduleNextSyncInvoked = false
    private(set) var syncNextDateSessionUniqueID: String?

    override func scheduleNextSync() {
        scheduleNextSyncInvoked = true
    }

    override func updateNextSyncDate(sessionUniqueID: String) {
        syncNextDateSessionUniqueID = sessionUniqueID
    }
}
