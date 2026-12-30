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

import Foundation

/**
 This class manages the lifecycle of a background `URLSession`. It creates it, keeps it alive, waits until the session
 finishes then tears it down. If a session is required while the previous is already destroyed then this class re-creates it.
 */
public class BackgroundURLSessionProvider: NSObject {
    public var session: URLSession {
        lock.withLock {
            if let activeSession = activeSession {
                return activeSession
            }
            let session = createSession()
            activeSession = session
            return session
        }
    }

    var isOpen: Bool { lock.withLock { activeSession != nil } }

    /// iOS closes the session on a thread of its own, while another one begins an upload.
    private let lock = NSRecursiveLock()
    private let startQueue = DispatchQueue(label: "BackgroundURLSessionProvider.start")
    private var activeSession: URLSession?
    /// A session that closes takes no new upload. The app would end with one.
    private var isClosing = false
    private var waitingForNewSession: [(URLSession) -> Void] = []
    private var newestCloseID = 0
    /// iOS gives the connection to one process at a time, and refuses the second one. It shows no uploads then, although there can be some.
    private(set) var isRefused = false
    /// The refusal can come after the empty list.
    var timeForRefusal: TimeInterval = 1
    private let sessionID: String
    private let sharedContainerID: String
    private let sessionConfigurationProtocolClasses: [AnyClass]?
    private let uploadProgressObserversCache: FileUploadProgressObserversCache
    /// The app gets the answers for all its accounts here, and each account has a database of its own. The parameter is the name of the upload. An answer
    /// that belongs to nobody goes nowhere. Nil in the share sheet, which sends the files of one account only.
    var findObserversCache: ((_ taskID: String?) -> FileUploadProgressObserversCache?)?

    /**
     - parameters:
        - sessionID: The background session identifier. Must be unique for each process (app / share extension).
        - sharedContainerID: The container identifier shared between the app and its extensions. Background URLSession read/write this directory.
        - sessionConfigurationProtocolClasses: Protocol handler configurations. Not needed by default, used for unit test targets only.
     */
    public init(
        sessionID: String,
        sharedContainerID: String,
        sessionConfigurationProtocolClasses: [AnyClass]? = nil,
        uploadProgressObserversCache: FileUploadProgressObserversCache
    ) {
        self.sessionID = sessionID
        self.sharedContainerID = sharedContainerID
        self.sessionConfigurationProtocolClasses = sessionConfigurationProtocolClasses
        self.uploadProgressObserversCache = uploadProgressObserversCache
    }

    /// iOS has given all answers that it had.
    var didGetAllAnswers: (() -> Void)?
    /// Not on the main thread.
    var taskDidEnd: (() -> Void)?
    /// The connection is gone. The next one needs a new session.
    var didClose: (() -> Void)?

    /// Two connections with the same name disturb each other, and the share sheet needs one too. So the app keeps its own no longer than it needs it.
    ///
    /// Call it on the main thread, and again at each answer: the time begins anew then. The answer for the second file of a hand-in can come a moment
    /// after the first one, when iOS has no running upload any more.
    /// - parameters:
    ///   - time: An upload that has ended while the app was closed is not among the running ones, and its answer comes a moment later.
    ///   - isBusy: True if the connection must stay. Then ask again when that has ended.
    func closeIfIdle(after time: TimeInterval, isBusy: @escaping () -> Bool) {
        newestCloseID += 1
        let id = newestCloseID
        DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in
            // In this order: `isOpen` waits while uploads begin, and the main thread must not.
            guard let self, id == newestCloseID, !isBusy(), isOpen else { return }
            session.getAllTasks { [weak self] tasks in
                if tasks.isEmpty, !isBusy() { self?.close() }
            }
        }
    }

    /// The uploads that run go on, and their answers still come.
    func close() {
        lock.withLock {
            guard let activeSession else { return }
            isClosing = true
            activeSession.finishTasksAndInvalidate()
        }
    }

    /// - parameters:
    ///   - start: Gets a session that takes new uploads, when the old one has closed. Nobody can close it in the meantime, so this must be quick and must
    ///     not wait for a database: another thread can have that one and wait for the session.
    func withOpenSession(_ start: @escaping (URLSession) -> Void) {
        startQueue.async { [self] in
            lock.withLock {
                guard !isClosing else { return waitingForNewSession.append(start) }
                start(session)
            }
        }
    }

    /// Closes the session after all that waits in `withOpenSession`.
    func closeAfterStart() {
        withOpenSession { [weak self] _ in self?.close() }
    }

    /// An older upload of the same file has the same name, and its answer would count for the new one.
    /// - parameters:
    ///   - names: Those of the files that go up again.
    ///   - completion: False if one of them is still there, or if the app cannot know it.
    func cancelUploads(named names: Set<String>, triesLeft: Int = 25, completion: @escaping (Bool) -> Void) {
        withOpenSession { [timeForRefusal] session in
            session.getAllTasks { tasks in
                let old = tasks.filter { $0.taskID.map(names.contains) == true }
                old.forEach { $0.cancel() }
                if old.isEmpty, !tasks.isEmpty { return completion(true) }
                guard triesLeft > 0 else { return completion(false) }
                DispatchQueue.main.asyncAfter(deadline: .now() + (old.isEmpty ? timeForRefusal : 0.2)) { [weak self] in
                    guard let self else { return completion(false) }
                    if old.isEmpty { return completion(!isRefused) }
                    cancelUploads(named: names, triesLeft: triesLeft - 1, completion: completion)
                }
            }
        }
    }

    /// - parameters:
    ///   - completion: Gets the names of the uploads that iOS still has. Nil if the app cannot know it, because the share sheet has the connection.
    func findRunningUploads(completion: @escaping (Set<String>?) -> Void) {
        session.getAllTasks { [timeForRefusal] tasks in
            guard tasks.isEmpty else { return completion(Set(tasks.compactMap(\.taskID))) }
            DispatchQueue.main.asyncAfter(deadline: .now() + timeForRefusal) { [weak self] in
                completion(self?.isRefused == false ? [] : nil)
            }
        }
    }

    private func checkRefusal(_ error: Error?) {
        if (error as? URLError)?.code == .backgroundSessionInUseByAnotherProcess { isRefused = true }
    }

    private func observersCache(for task: URLSessionTask) -> FileUploadProgressObserversCache? {
        guard let findObserversCache else { return uploadProgressObserversCache }
        return findObserversCache(task.taskID)
    }

    private func createSession() -> URLSession {
        isRefused = false
        let configuration: URLSessionConfiguration

        if let sessionConfigurationProtocolClasses {
            configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = sessionConfigurationProtocolClasses
        } else {
            configuration = URLSessionConfiguration.background(withIdentifier: sessionID)
        }
        configuration.sharedContainerIdentifier = sharedContainerID
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }
}

extension BackgroundURLSessionProvider: URLSessionDelegate {
    /**
     The session became invalid and it's no longer safe to use. We clear up the cached instance so next time a new session will be created.
     */
    public func urlSession(_: URLSession, didBecomeInvalidWithError error: Error?) {
        checkRefusal(error)
        let waiting = lock.withLock { () -> [(URLSession) -> Void] in
            defer { waitingForNewSession = [] }
            activeSession = nil
            isClosing = false
            return waitingForNewSession
        }
        waiting.forEach(withOpenSession)
        didClose?()
    }

    /**
     If there are no more events to handle in this background session then we invalidate it. The completion handler received via
     `UIApplicationDelegate:handleEventsForBackgroundURLSession` is called when the work with these events has ended too.
     */
    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        didGetAllAnswers?()
        close()
    }
}

extension BackgroundURLSessionProvider: URLSessionTaskDelegate {
    public func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        observersCache(for: task)?.urlSession(session, task: task, didSendBodyData: bytesSent, totalBytesSent: totalBytesSent, totalBytesExpectedToSend: totalBytesExpectedToSend)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        checkRefusal(error)
        observersCache(for: task)?.urlSession(session, task: task, didCompleteWithError: error)
        taskDidEnd?()
    }
}

extension BackgroundURLSessionProvider: URLSessionDataDelegate {
    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        observersCache(for: dataTask)?.urlSession(session, dataTask: dataTask, didReceive: data)
    }
}
