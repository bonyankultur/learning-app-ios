//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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

class BackgroundURLSessionProviderTests: CoreTestCase {
    private var testee: BackgroundURLSessionProvider!
    private var mockUploadProgressObserversCache: MockFileUploadProgressObserversCache!

    override func setUp() {
        super.setUp()
        mockUploadProgressObserversCache = MockFileUploadProgressObserversCache()
        testee = BackgroundURLSessionProvider(sessionID: "testSession", sharedContainerID: "testContainer", uploadProgressObserversCache: mockUploadProgressObserversCache)
    }

    override func tearDown() {
        testee = nil
        mockUploadProgressObserversCache = nil
        super.tearDown()
    }

    // MARK: - URLSession Lifecycle Tests

    func testURLSessionProperties() {
        let session = testee.session
        XCTAssertEqual(session.configuration.sharedContainerIdentifier, "testContainer")
        XCTAssertEqual(session.configuration.identifier, "testSession")
    }

    func testCachesURLSession() {
        let session1 = testee.session
        let session2 = testee.session
        XCTAssertEqual(session1, session2)
    }

    func testCreatesNewSessionIfSessionBecameInvalid() {
        testee = BackgroundURLSessionProvider(
            sessionID: "testSession",
            sharedContainerID: "testContainer",
            sessionConfigurationProtocolClasses: [URLProtocolMock.self],
            uploadProgressObserversCache: mockUploadProgressObserversCache
        )

        let oldSession = testee.session
        oldSession.invalidateAndCancel()
        RunLoop.main.run(until: Date() + 1)
        XCTAssertNotEqual(oldSession, testee.session)
    }

    // MARK: - Event Forwarding To Upload Observer Tests

    func testForwardsURLSessionEventsToProgressObserver() {
        XCTAssertNil(mockUploadProgressObserversCache.receivedProgressUpdate)
        XCTAssertNil(mockUploadProgressObserversCache.receivedCompletionError)
        XCTAssertNil(mockUploadProgressObserversCache.receivedData)
        let mockTask = api.urlSession.dataTask(with: .make())

        testee.urlSession(api.urlSession, task: mockTask, didSendBodyData: 1, totalBytesSent: 2, totalBytesExpectedToSend: 3)

        let progressResult = mockUploadProgressObserversCache.receivedProgressUpdate
        XCTAssertEqual(progressResult?.bytesSent, 1)
        XCTAssertEqual(progressResult?.totalBytesSent, 2)
        XCTAssertEqual(progressResult?.totalBytesExpectedToSend, 3)

        testee.urlSession(api.urlSession, dataTask: mockTask, didReceive: "test".data(using: .utf8)!)
        XCTAssertEqual(mockUploadProgressObserversCache.receivedData, "test".data(using: .utf8)!)

        testee.urlSession(api.urlSession, task: mockTask, didCompleteWithError: NSError.instructureError("test error"))
        XCTAssertEqual(mockUploadProgressObserversCache.receivedCompletionError?.localizedDescription, NSError.instructureError("test error").localizedDescription)
    }

    /// A session that closes takes no new upload, and the app would end with one.
    func test_withOpenSession_whenTheSessionCloses_shouldWaitForTheNextOne() {
        testee = BackgroundURLSessionProvider(
            sessionID: "testSession",
            sharedContainerID: "testContainer",
            sessionConfigurationProtocolClasses: [URLProtocolMock.self],
            uploadProgressObserversCache: mockUploadProgressObserversCache
        )
        var sessions: [URLSession] = []

        // WHEN it is open
        testee.withOpenSession { session in DispatchQueue.main.async { sessions.append(session) } }
        waitUntil(5) { sessions.count == 1 }
        // THEN
        XCTAssertEqual(sessions.count, 1)

        // WHEN it closes
        testee.close()
        testee.withOpenSession { session in
            session.dataTask(with: .make()).cancel()
            DispatchQueue.main.async { sessions.append(session) }
        }
        // THEN
        waitUntil(5) { sessions.count == 2 }
        XCTAssertEqual(sessions.count, 2)
        XCTAssertNotEqual(sessions.first, sessions.last)
        XCTAssertEqual(testee.isOpen, true)
    }

    /// Its answer would count for the new upload of the same file.
    func test_cancelUploads_shouldEndOnlyThoseOfTheFiles() {
        testee = BackgroundURLSessionProvider(
            sessionID: "testSession",
            sharedContainerID: "testContainer",
            sessionConfigurationProtocolClasses: [URLProtocolSilentMock.self],
            uploadProgressObserversCache: mockUploadProgressObserversCache
        )
        let tasks = ["file 1", "file 2", "some other file"].map { name in
            let task = testee.session.dataTask(with: .make())
            task.taskID = name
            task.resume()
            return task
        }
        defer { testee.session.invalidateAndCancel() }
        var results: [Bool] = []

        testee.cancelUploads(named: ["file 1", "file 2"]) { result in DispatchQueue.main.async { results.append(result) } }
        waitUntil(5) { !results.isEmpty }

        XCTAssertEqual(results, [true])
        XCTAssertEqual(tasks.map { $0.state == .running }, [false, false, true])
    }

    func test_findRunningUploads_whenAnotherProcessHasTheConnection_shouldNotSayThatThereAreNone() {
        testee = BackgroundURLSessionProvider(
            sessionID: "testSession",
            sharedContainerID: "testContainer",
            sessionConfigurationProtocolClasses: [URLProtocolMock.self],
            uploadProgressObserversCache: mockUploadProgressObserversCache
        )
        testee.timeForRefusal = 0.3
        var answers: [Set<String>?] = []

        // WHEN
        testee.findRunningUploads { answers.append($0) }
        waitUntil(5) { answers.count == 1 }
        // THEN
        XCTAssertEqual(answers, [[]])

        // WHEN the refusal comes after the empty list
        testee.findRunningUploads { answers.append($0) }
        let task = api.urlSession.dataTask(with: .make())
        testee.urlSession(api.urlSession, task: task, didCompleteWithError: URLError(.backgroundSessionInUseByAnotherProcess))
        waitUntil(5) { answers.count == 2 }
        // THEN
        XCTAssertEqual(answers, [[], nil])
    }

    func test_closeIfIdle_whenAnAnswerComesInTheMeantime_shouldWaitAgain() {
        testee = BackgroundURLSessionProvider(
            sessionID: "testSession",
            sharedContainerID: "testContainer",
            sessionConfigurationProtocolClasses: [URLProtocolMock.self],
            uploadProgressObserversCache: mockUploadProgressObserversCache
        )
        _ = testee.session
        testee.closeIfIdle(after: 0.5) { false }
        RunLoop.main.run(until: Date() + 0.3)

        // WHEN the answer for the first file comes
        testee.closeIfIdle(after: 0.5) { false }
        RunLoop.main.run(until: Date() + 0.35)
        // THEN the one for the second file still has its time
        XCTAssertEqual(testee.isOpen, true)

        waitUntil(5) { !testee.isOpen }
        XCTAssertEqual(testee.isOpen, false)
    }

    func test_findObserversCache_shouldDecideWhoGetsTheAnswer() {
        let other = MockFileUploadProgressObserversCache()
        testee.findObserversCache = { $0 == "some name" ? other : nil }
        let task = api.urlSession.dataTask(with: .make())
        let data = Data("some answer".utf8)

        // WHEN nobody knows it
        testee.urlSession(api.urlSession, dataTask: task, didReceive: data)
        // THEN
        XCTAssertEqual(other.receivedData, nil)

        // WHEN
        task.taskID = "some name"
        testee.urlSession(api.urlSession, dataTask: task, didReceive: data)
        // THEN
        XCTAssertEqual(other.receivedData, data)
        XCTAssertEqual(mockUploadProgressObserversCache.receivedData, nil)
    }
}

final class MockFileUploadProgressObserversCache: FileUploadProgressObserversCache {
    public nonisolated(unsafe) var receivedProgressUpdate: (bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64)?
    public nonisolated(unsafe) var receivedCompletionError: Error?
    public nonisolated(unsafe) var receivedData: Data?

    init() {
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        super.init(context: context, factory: { _, _ in
            FileUploadProgressObserver(context: context, fileUploadItemID: NSManagedObjectID())
        })
    }

    public override func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        receivedProgressUpdate = (bytesSent, totalBytesSent, totalBytesExpectedToSend)
    }

    public override func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        receivedCompletionError = error
    }

    public override func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        receivedData = data
    }
}

private class URLProtocolMock: URLProtocol {
    override class func canInit(with _: URLRequest) -> Bool {
        return true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        return request
    }

    override func startLoading() {}

    override func stopLoading() {}
}

/// Its requests get no answer.
private class URLProtocolSilentMock: URLProtocol {
    override class func canInit(with _: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {}
    override func stopLoading() {}
}
