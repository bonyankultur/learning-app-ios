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

import Foundation

/// One open line. A test has a stand-in for it.
protocol LivelineConnection: AnyObject {
    func ping(didAnswer: @escaping () -> Void)
    /// Nothing is called any more after this.
    func close()
}

protocol LivelineTransport {
    /// - parameters:
    ///   - completion: Called on the main thread.
    func askStatus(of server: URL, completion: @escaping (LivelineRules.Status) -> Void)
    /// All is called on the main thread, and `didEnd` once at most.
    func connect(
        to server: URL,
        key: String,
        didHear: @escaping (String) -> Void,
        didEnd: @escaping (LivelineRules.End) -> Void
    ) -> LivelineConnection
}

/// The line of the system. It has sessions of its own, apart from `API`: nothing of it gets into a log or a fault report, and the key of the
/// person cannot go to another server, because no redirect is followed.
final class LivelineWebTransport: LivelineTransport {
    private static let path = "liveline/v1"
    private static let statusTimeout: TimeInterval = 5

    private lazy var statusSession = URLSession(configuration: .liveline, delegate: NoRedirect(), delegateQueue: .main)

    func askStatus(of server: URL, completion: @escaping (LivelineRules.Status) -> Void) {
        let url = server.appendingPathComponent(Self.path).appendingPathComponent("status")
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: Self.statusTimeout)
        statusSession.dataTask(with: request) { body, response, _ in
            completion(LivelineRules.status(httpStatus: (response as? HTTPURLResponse)?.statusCode, body: body))
        }.resume()
    }

    func connect(
        to server: URL,
        key: String,
        didHear: @escaping (String) -> Void,
        didEnd: @escaping (LivelineRules.End) -> Void
    ) -> LivelineConnection {
        LivelineWebSocket(request: Self.request(to: server, key: key), didHear: didHear, didEnd: didEnd)
    }

    /// The key stands only in the header. An address can get into the log of a server.
    static func request(to server: URL, key: String) -> URLRequest {
        var address = URLComponents.parse(server.appendingPathComponent(path))
        address.scheme = "wss"
        var request = URLRequest(url: address.url ?? server)
        request.setValue("Bearer \(key)", forHTTPHeaderField: HttpHeader.authorization)
        return request
    }
}

private class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _: URLSession,
        task _: URLSessionTask,
        willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private extension URLSessionConfiguration {
    /// Keeps nothing, and sends no cookie of the web pages.
    static var liveline: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        return configuration
    }
}

private final class LivelineWebSocket: NoRedirect, LivelineConnection, URLSessionWebSocketDelegate {
    private var didHear: ((String) -> Void)?
    private var didEnd: ((LivelineRules.End) -> Void)?
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var hasHeard = false

    init(request: URLRequest, didHear: @escaping (String) -> Void, didEnd: @escaping (LivelineRules.End) -> Void) {
        self.didHear = didHear
        self.didEnd = didEnd
        super.init()
        // It keeps its delegate until it is invalidated, see `forgetAll`.
        let session = URLSession(configuration: .liveline, delegate: self, delegateQueue: .main)
        let task = session.webSocketTask(with: request)
        self.session = session
        self.task = task
        task.resume()
        listen()
    }

    func ping(didAnswer: @escaping () -> Void) {
        task?.sendPing { error in
            guard error == nil else { return }
            DispatchQueue.main.async(execute: didAnswer)
        }
    }

    func close() {
        if hasHeard {
            task?.cancel(with: .goingAway, reason: nil)
        } else {
            // It can still be on its way to the server, and must not get there after its end.
            task?.cancel()
        }
        forgetAll()
    }

    private func forgetAll() {
        didHear = nil
        didEnd = nil
        task = nil
        session?.finishTasksAndInvalidate()
        session = nil
    }

    private func listen() {
        task?.receive { [weak self] result in
            DispatchQueue.main.async {
                // After a failure the end comes too, and it knows the code.
                guard let self, case .success(let message) = result else { return }
                self.hasHeard = true
                if case .string(let text) = message { self.didHear?(text) }
                self.listen()
            }
        }
    }

    private func end(_ task: URLSessionTask, closeCode: Int?, reason: Data?) {
        guard let didEnd else { return }
        forgetAll()
        didEnd(LivelineRules.end(
            closeCode: closeCode,
            reason: reason.flatMap { String(bytes: $0, encoding: .utf8) },
            httpStatus: (task.response as? HTTPURLResponse)?.statusCode
        ))
    }

    // MARK: - URLSessionWebSocketDelegate

    func urlSession(_: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        end(webSocketTask, closeCode: closeCode.rawValue, reason: reason)
    }

    func urlSession(_: URLSession, task: URLSessionTask, didCompleteWithError _: Error?) {
        let webSocketTask = task as? URLSessionWebSocketTask
        end(task, closeCode: webSocketTask?.closeCode.rawValue, reason: webSocketTask?.closeReason)
    }
}
