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
import Sentry

/// Crash and error reports of the school, in its own project at Sentry.
///
/// A build sends only if the school puts its address (the DSN) into the app before it signs it, see scripts/dress-app.py.
/// The public code has none, so it sends nothing. Tests never send.
///
/// Sent: crashes, starts that the system ended, hangs, handled errors by their fixed names, the time of an app start and
/// of a screen, and each request as its pattern with its result and time.
/// Never sent: names, accounts, ids of people, classes or courses, texts, file names, request contents, headers, query
/// strings, pictures of the screen, and session recordings. `TelemetryScrubber` decides what a text may say.
/// Sentry knows a phone only by a random number that it makes at the first start.
public enum SchoolTelemetry {

    private static let logHandler = LogHandler()
    private(set) static var isStarted = false

    public static func start(bundle: Bundle = .main) {
        let dsn = bundle.object(forInfoDictionaryKey: "SentryDSN") as? String ?? ""
        guard !isStarted, !dsn.isEmpty, NSClassFromString("XCTestCase") == nil else { return }
        let environment = bundle.object(forInfoDictionaryKey: "SentryEnvironment") as? String ?? "development"

        SentrySDK.start { configure($0, dsn: dsn, environment: environment) }
        isStarted = true
        RemoteLogger.shared.handler = logHandler
        #if DEBUG
        runTestIfAsked()
        #endif
    }

    private static func configure(_ options: Options, dsn: String, environment: String) {
        options.dsn = dsn
        options.environment = environment
        options.debug = false

        // Nothing about the person or the screen.
        options.sendDefaultPii = false
        options.attachScreenshot = false
        options.attachViewHierarchy = false
        options.sessionReplay.sessionSampleRate = 0
        options.sessionReplay.onErrorSampleRate = 0

        options.enableMetricKit = true
        options.enableWatchdogTerminationTracking = true

        // The package's own recording of requests, files and taps would hold full addresses, file names and labels.
        options.tracesSampleRate = 1
        options.tracePropagationTargets = []
        options.enableCaptureFailedRequests = false
        options.enableNetworkTracking = false
        options.enableNetworkBreadcrumbs = false
        options.enableFileIOTracing = false
        options.enableCoreDataTracing = false
        options.enableUserInteractionTracing = false

        options.beforeBreadcrumb = { scrub($0) }
        options.beforeSend = { scrub($0) }
        options.beforeSendSpan = { scrub($0) }
    }

    // MARK: - The last check before something is sent

    /// Only our own route lines and the state of the app stay.
    private static func scrub(_ crumb: Breadcrumb) -> Breadcrumb? {
        switch crumb.category {
        case routeCategory:
            return crumb
        case "app.lifecycle", "device.event", "device.orientation", "device.connectivity":
            crumb.message = nil
            for (key, value) in crumb.data ?? [:] where !["state", "action", "level", "plugged", "connectivity"].contains(key) || value is [Any] {
                crumb.setData(value: nil, key: key)
            }
            return crumb
        default:
            return nil
        }
    }

    private static func scrub(_ event: Event) -> Event? {
        event.request = nil
        event.serverName = nil
        event.extra = nil
        event.user = event.user?.userId.map { Sentry.User(userId: $0) }
        if let message = event.message {
            let text: String? = message.formatted
            event.message = SentryMessage(formatted: TelemetryScrubber.errorName(text ?? ""))
        }
        event.exceptions?.forEach { exception in
            exception.value = exception.value.map { TelemetryScrubber.crashReason($0) }
            exception.mechanism?.data = nil
        }
        event.breadcrumbs = event.breadcrumbs?.compactMap { scrub($0) }
        return event
    }

    /// Requests are described by our own code. The names of other parts of a trace are types in the code.
    private static func scrub(_ span: Span) -> Span? {
        if span.operation != requestOperation, let name = span.spanDescription {
            span.spanDescription = TelemetryScrubber.text(name)
        }
        return span
    }

    // MARK: - What the app reports

    private static let routeCategory = "navigation.route"
    private static let requestOperation = "http.client"

    private final class LogHandler: RemoteLogHandler {

        func handleError(_ name: String, reason: String) {
            let name = TelemetryScrubber.errorName(name)
            let event = Event(level: .error)
            event.message = SentryMessage(formatted: name)
            event.fingerprint = [name]
            SentrySDK.capture(event: event)
        }

        func handleBreadcrumb(_ name: String) {
            guard let text = TelemetryScrubber.breadcrumb(name) else { return }
            let crumb = Breadcrumb(level: .info, category: routeCategory)
            crumb.type = "navigation"
            crumb.message = text
            SentrySDK.addBreadcrumb(crumb)
        }
    }

    /// One request, from its start to its answer.
    struct Request {
        fileprivate let span: Span?

        func finish(response: URLResponse?, error: Error?) {
            guard let span else { return }
            let status = (response as? HTTPURLResponse)?.statusCode
            if let status { span.setData(value: status, key: "http.response.status_code") }
            let result: SentrySpanStatus = switch (status, (error as? URLError)?.code) {
            case (.some(200..<400), _): .ok
            case (401?, _): .unauthenticated
            case (403?, _): .permissionDenied
            case (404?, _): .notFound
            case (.some(400..<500), _): .invalidArgument
            case (_, .cancelled?): .cancelled
            case (_, .timedOut?): .deadlineExceeded
            default: .internalError
            }
            span.finish(status: result)
        }
    }

    static func request(_ request: URLRequest) -> Request {
        guard isStarted, let url = request.url?.absoluteString else { return Request(span: nil) }
        let method = request.httpMethod ?? "GET"
        let span = SentrySDK.span?.startChild(
            operation: requestOperation,
            description: "\(method) \(TelemetryScrubber.pattern(url: url))"
        )
        span?.setData(value: method, key: "http.request.method")
        return Request(span: span)
    }

    /// A screen came to the front. Its requests of the next seconds belong to it.
    static func screen(_ name: String) {
        guard isStarted else { return }
        let transaction = SentrySDK.startTransaction(
            name: "screen " + TelemetryScrubber.pattern(route: name),
            operation: "ui.load",
            bindToScope: true
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { transaction.finish() }
    }

    // MARK: - Proof

    #if DEBUG
    /// Makes one handled error and one crash with invented private texts in them, to prove that these are not sent.
    private static func runTestIfAsked() {
        guard ProcessInfo.processInfo.environment["SCHOOL_TELEMETRY_TEST"] == "1" else { return }
        RemoteLogger.shared.logBreadcrumb(route: "/courses/4711/pages/secret-diary-of-anna?user=anna")
        RemoteLogger.shared.logError(name: "Telemetry test", reason: "Anna Exempel anna@example.com homework.pdf course 4711")
        RemoteLogger.shared.logError(name: "Anna Exempel could not open homework.pdf")
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            fatalError("Telemetry test crash \"Anna Exempel\" anna@example.com https://example.com/courses/4711 token abcdefgh12345678ijkl")
        }
    }
    #endif
}
