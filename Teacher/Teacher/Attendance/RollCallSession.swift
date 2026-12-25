//
// This file is part of Canvas.
// Copyright (C) 2017-present  Instructure, Inc.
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

import UIKit
import WebKit
import Core

enum RollCallError: Error, Equatable {
    /// The teacher has no right to mark this group. Asking again does not help.
    case refused
    /// Another phone cleared this mark a moment ago.
    case gone
    /// The tool did not open, or the server did not answer as expected.
    case failed
}

/// The way to the attendance server. Canvas opens the tool in a hidden browser, and its login is then used for the requests.
///
/// The session opens at the first request, and once again when the server has forgotten it. All answers come on the main thread.
class RollCallSession: NSObject, WKNavigationDelegate {
    enum State {
        case closed
        case fetchingLaunchURL
        case launchingTool(WKWebView)
        case active(API)
    }

    private(set) var state = State.closed

    let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .formatted(Status.dateFormatter)
        return decoder
    }()

    let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .formatted(Status.dateFormatter)
        return encoder
    }()

    /// Comes from the tool in Canvas, see `open()`.
    var baseURL: URL?
    let context: Context
    let env: AppEnvironment
    let toolID: String

    /// The hidden browser gives no sign when a page never comes.
    private let launchTimeLimit: TimeInterval = 30
    private var launchTimer: Timer?
    private var waitingForLaunch: [(Result<API, RollCallError>) -> Void] = []

    init(context: Context, toolID: String, env: AppEnvironment = .shared) {
        self.context = context
        self.toolID = toolID
        self.env = env
        super.init()
    }

    // MARK: - Requests

    /// Only the groups of the class that this teacher may mark.
    func fetchGroups(completed: @escaping (Result<[AttendanceGroup], RollCallError>) -> Void) {
        send(path: "/courses/\(context.id)/sections") { [decoder] result in
            completed(result.decoded(by: decoder))
        }
    }

    func fetchStatuses(section: String, date: Date, completed: @escaping (Result<[Status], RollCallError>) -> Void) {
        let date = Status.dateFormatter.string(from: date)
        send(path: "/statuses?section_id=\(section)&class_date=\(date)") { [decoder] result in
            completed(result.decoded(by: decoder))
        }
    }

    /// The answer is the mark that the server has now.
    func updateStatus(_ status: Status, completed: @escaping (Result<Status, RollCallError>) -> Void) {
        var path = "/statuses"
        var method = APIMethod.post
        if let id = status.id?.value {
            path += "/\(id)"
            method = status.attendance == nil ? .delete : .put
        }

        send(path: path, method: method, body: try? encoder.encode(status)) { [self] result in
            var withoutID = status
            withoutID.id = nil
            switch result {
            case .success where status.attendance == nil:
                completed(.success(withoutID))
            case .failure(.gone) where status.attendance == nil:
                completed(.success(withoutID))
            case .failure(.gone) where status.id != nil:
                updateStatus(withoutID, completed: completed)
            default:
                completed(result.decoded(by: decoder))
            }
        }
    }

    /// Marks everybody without a mark on this day as present. The server keeps each mark that is there already,
    /// also one that another phone made a moment ago. The answer is the whole list.
    func markRestAsPresent(section: String, date: Date, completed: @escaping (Result<[Status], RollCallError>) -> Void) {
        let body = ["section_id": section, "class_date": Status.dateFormatter.string(from: date)]
        send(path: "/statuses/mark_rest", method: .post, body: try? encoder.encode(body)) { [decoder] result in
            completed(result.decoded(by: decoder))
        }
    }

    private func send(
        path: String,
        method: APIMethod = .get,
        body: Data? = nil,
        canOpenAgain: Bool = true,
        completed: @escaping (Result<Data, RollCallError>) -> Void
    ) {
        whenOpen { [self] result in
            guard case .success(let api) = result, let url = URL(string: path, relativeTo: baseURL) else {
                return completed(.failure(.failed))
            }
            var request = URLRequest(url: url)
            request.httpMethod = method.rawValue.uppercased()
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if body != nil {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }

            api.makeRequest(request, refreshToken: false) { [self] data, response, error in performUIUpdate { [self] in
                let code = (response as? HTTPURLResponse)?.statusCode ?? 200
                if canOpenAgain, Self.isSessionOver(code: code, data: data) {
                    // Another request can have opened the session again in the meantime.
                    if case .active(let current) = state, current === api { state = .closed }
                    return send(path: path, method: method, body: body, canOpenAgain: false, completed: completed)
                }
                if code == 403 { return completed(.failure(.refused)) }
                if code == 404 { return completed(.failure(.gone)) }
                guard let data, error == nil, code < 400 else { return completed(.failure(.failed)) }
                completed(.success(data))
            } }
        }
    }

    /// The server says "open_again" when it has forgotten the session. An old security code gives a 422 with a web page,
    /// and a 422 with JSON is about the values that were sent.
    private static func isSessionOver(code: Int, data: Data?) -> Bool {
        let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        let error = (json as? [String: Any])?["error"] as? String
        return code == 401 || (code == 403 && error == "open_again") || (code == 422 && json == nil)
    }

    // MARK: - Opening

    private func whenOpen(_ action: @escaping (Result<API, RollCallError>) -> Void) {
        switch state {
        case .active(let api):
            action(.success(api))
        case .fetchingLaunchURL, .launchingTool:
            waitingForLaunch.append(action)
        case .closed:
            waitingForLaunch.append(action)
            open()
        }
    }

    private func open() {
        state = .fetchingLaunchURL
        // The address of the server is in Canvas only. So the app does not need to know it.
        let request = GetCourseNavigationToolsRequest(courseContextsCodes: [context.canvasContextID])
        env.api.makeRequest(request) { [self] tools, _, _ in performUIUpdate { [self] in
            guard let address = tools?.first(where: { $0.id == toolID })?.url.flatMap(Self.serverAddress) else {
                return finishOpening(.failure(.failed))
            }
            fetchLaunchURL(address: address)
        } }
    }

    private static func serverAddress(of url: URL) -> URL? {
        var components = URLComponents()
        components.scheme = url.scheme
        components.host = url.host()
        components.port = url.port
        return components.url
    }

    func fetchLaunchURL(address: URL) {
        baseURL = address
        state = .fetchingLaunchURL
        let tools = LTITools(context: context, id: toolID, launchType: .course_navigation, isQuizLTI: false, env: env)
        tools.getSessionlessLaunchURL { [self] url in performUIUpdate { [self] in
            guard let url else { return finishOpening(.failure(.failed)) }
            launch(url: url)
        } }
    }

    private func launch(url: URL) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        state = .launchingTool(webView)
        launchTimer = Timer.scheduledTimer(withTimeInterval: launchTimeLimit, repeats: false) { [self] _ in
            finishOpening(.failure(.failed))
        }
        webView.load(URLRequest(url: url))
    }

    func finishOpening(_ result: Result<API, RollCallError>) {
        launchTimer?.invalidate()
        launchTimer = nil
        if case .success(let api) = result {
            state = .active(api)
        } else {
            state = .closed
        }
        let actions = waitingForLaunch
        waitingForLaunch = []
        actions.forEach { $0(result) }
    }

    private func isLaunching(_ webView: WKWebView) -> Bool {
        guard case .launchingTool(let current) = state else { return false }
        return current === webView
    }

    func webView(_ webView: WKWebView, didFinish: WKNavigation!) {
        guard isLaunching(webView), webView.url?.host == baseURL?.host else { return }

        // Force cookies to flush. Only works on device. Simulator is flaky.
        webView.evaluateJavaScript("(document.querySelector('meta[name=\"csrf-token\"]') || {}).content || ''") { [self] value, _ in
            guard isLaunching(webView) else { return }
            guard let csrf = value as? String, !csrf.isEmpty else { return finishOpening(.failure(.failed)) }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [self] cookies in
                guard isLaunching(webView) else { return }
                let config = URLSessionConfiguration.ephemeral
                config.httpAdditionalHeaders = [ "X-CSRF-Token": csrf ]
                for cookie in cookies {
                    config.httpCookieStorage?.setCookie(cookie)
                }
                finishOpening(.success(API(urlSession: URLSession(configuration: config))))
            }
        }
    }

    func webView(_ webView: WKWebView, didFail: WKNavigation!, withError error: Error) {
        launchDidFail(in: webView, error: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation: WKNavigation!, withError error: Error) {
        launchDidFail(in: webView, error: error)
    }

    private func launchDidFail(in webView: WKWebView, error: Error) {
        // A page that sends the browser on to the next page is cancelled, and that is not a fault.
        guard isLaunching(webView), (error as NSError).code != NSURLErrorCancelled else { return }
        finishOpening(.failure(.failed))
    }
}

private extension Result where Success == Data, Failure == RollCallError {
    func decoded<T: Decodable>(by decoder: JSONDecoder) -> Result<T, RollCallError> {
        flatMap { data in
            (try? decoder.decode(T.self, from: data)).map { Result<T, RollCallError>.success($0) } ?? .failure(.failed)
        }
    }
}
