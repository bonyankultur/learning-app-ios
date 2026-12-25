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

import PDFKit
import Sentry
import UIKit
import WebKit

/// Crash and error reports of the school, in its own project at Sentry.
///
/// A build sends only if the school puts its address (the DSN) into the app before it signs it, see scripts/dress-app.py.
/// The public code has none, so it sends nothing. Tests never send.
///
/// Sent: crashes, starts that the system ended, hangs, handled errors by their fixed names, each error that a person sees
/// by its place and code, the time of an app start and of a screen, each request as its pattern with its result and
/// time, and the few log lines and numbers that `TelemetryScrubber` has on its list.
/// Never sent: names, accounts, ids of people, classes or courses, texts, file names, request contents, headers, query
/// strings, touches, and what a screen shows. `TelemetryScrubber` decides what a text may say, and that only the few
/// adults who test the app may send pictures of the screen after an error, with all contents covered.
/// Sentry knows a phone only by a random number that it makes at the first start.
public enum SchoolTelemetry {

    /// These have their own price at Sentry when a month is above the plan. Our plan has no budget for more, so Sentry drops
    /// what is above it and charges nothing. If somebody sets such a budget, look at these again. The profiles of a month
    /// are 150 hours for all apps together, so they are used up first.
    enum Extra: CaseIterable {
        case logs, metrics, profiles, replays

        /// Off for everybody, or on for the testers only.
        private var isSwitchedOn: Bool {
            switch self {
            case .logs: true
            case .metrics: true
            case .profiles: true
            // A covered screen is one flat colour, which tells less than the line `screen.open`.
            case .replays: false
            }
        }

        func isOn(environment: String?) -> Bool {
            (isSwitchedOn || isProof) && TelemetryScrubber.isForTesters(environment: environment)
        }
    }

    /// The test run on GitHub sends all kinds of data to a receiver on its own Mac.
    static let isProof: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.environment["SCHOOL_TELEMETRY_TEST"] == "1"
        #else
        false
        #endif
    }()

    private static let logHandler = LogHandler()
    private(set) static var isStarted = false
    /// Takes the errors that a person sees, the lines and the numbers. Without a school's address there is none, so nothing happens.
    static var receiver: TelemetryReceiver?

    public static func start(bundle: Bundle = .main) {
        let dsn = bundle.object(forInfoDictionaryKey: "SentryDSN") as? String ?? ""
        guard !isStarted, !dsn.isEmpty, NSClassFromString("XCTestCase") == nil else { return }
        let environment = bundle.object(forInfoDictionaryKey: "SentryEnvironment") as? String ?? "development"

        SentrySDK.start { configure($0, dsn: dsn, environment: environment) }
        isStarted = true
        RemoteLogger.shared.handler = logHandler
        receiver = SentryReceiver()
        // Where a finger touches the keyboard tells what is typed, also a password.
        SentrySDK.replay.pauseTouchTracking()
        #if DEBUG
        runTestIfAsked()
        #endif
    }

    static func configure(_ options: Options, dsn: String, environment: String) {
        options.dsn = dsn
        options.environment = environment
        options.debug = false

        // Nothing about the person or the screen.
        options.sendDefaultPii = false
        options.attachScreenshot = false
        options.attachViewHierarchy = false
        coverTheScreen(options.sessionReplay)
        let mayRecord = TelemetryScrubber.mayRecordTheScreen(environment: environment, system: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
        options.sessionReplay.sessionSampleRate = 0
        options.sessionReplay.onErrorSampleRate = Extra.replays.isOn(environment: environment) && mayRecord ? 1 : 0

        options.enableMetricKit = true
        options.enableWatchdogTerminationTracking = true

        #if TEST_MENU
        // Without a network each page adds an entry, and the oldest goes first. A fault report must not be lost that way.
        options.maxCacheItems = 300
        #endif

        // The package's own recording of requests, files and taps would hold full addresses, file names and labels.
        options.tracesSampleRate = 1
        options.tracePropagationTargets = []
        options.enableCaptureFailedRequests = false
        options.enableNetworkTracking = false
        options.enableNetworkBreadcrumbs = false
        options.enableFileIOTracing = false
        options.enableCoreDataTracing = false
        options.enableUserInteractionTracing = false

        // Only our own lines. The package does not read what the app prints, and it must stay so.
        options.enableLogs = Extra.logs.isOn(environment: environment)

        // A profile holds the names of the functions that ran, and no values. Rate 1 records each screen and is only right
        // while a few people test. Make it much lower before many people use the app: it costs battery, data and money.
        // One opened screen counts as a whole minute of profile, because the package only stops at the end of a minute.
        if Extra.profiles.isOn(environment: environment) {
            options.configureProfiling = {
                $0.lifecycle = .trace
                $0.sessionSampleRate = 1
            }
        }

        options.beforeSendLog = { scrub($0) }
        // The package makes numbers of its own too, and `enableMetrics` does not stop them. This drops them.
        let sendsMetrics = Extra.metrics.isOn(environment: environment)
        options.beforeSendMetric = { sendsMetrics ? scrub($0) : nil }
        options.beforeBreadcrumb = { scrub($0) }
        options.beforeSend = { scrub($0) }
        options.beforeSendSpan = { scrub($0) }
    }

    /// Covers a whole screen in a replay, for screens that hold more than single texts and pictures.
    static func cover(_ view: UIView) {
        guard isStarted else { return }
        SentrySDK.replay.maskView(view)
    }

    private static func coverTheScreen(_ replay: SentryReplayOptions) {
        replay.maskAllText = true
        replay.maskAllImages = true
        replay.maskedViewClasses = [UILabel.self, UITextView.self, UITextField.self, UIImageView.self, WKWebView.self, PDFView.self]
        replay.unmaskedViewClasses = []
        // "Exclude" means that the package does not look into the view, and covers all of it instead.
        TelemetryScrubber.coveredViews.forEach(replay.excludeViewTypeFromSubtreeTraversal)
        replay.networkDetailAllowUrls = []
        replay.networkCaptureBodies = false
        replay.networkRequestHeaders = []
        replay.networkResponseHeaders = []
        replay.quality = .low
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
        event.exceptions?.forEach { exception in
            exception.value = exception.value.map { TelemetryScrubber.crashReason($0) }
            exception.mechanism?.data = nil
        }
        let tags = event.tags ?? [:]
        event.tags = nil
        if let place = tags[placeTag], let fields = TelemetryScrubber.allowed(place, tags, as: .error) {
            describe(event, as: place, fields)
        } else if let message = event.message {
            let text: String? = message.formatted
            event.message = SentryMessage(formatted: TelemetryScrubber.errorName(text ?? ""))
        }
        event.breadcrumbs = event.breadcrumbs?.compactMap { scrub($0) }
        // The names of the screens in a replay. The package does not show this field to an app, so it is set by its name.
        if event.type == "replay_video", event.responds(to: NSSelectorFromString("setUrls:")) {
            event.setValue([String](), forKey: "urls")
        }
        return event
    }

    /// The package has put its own fields into the line before this, so they are checked too.
    private static func scrub(_ log: SentryLog) -> SentryLog? {
        let texts = log.attributes.compactMapValues { $0.value as? String }
        guard let fields = TelemetryScrubber.allowed(log.body, texts, as: .log) else { return nil }
        log.attributes = log.attributes.filter { fields[$0.key] != nil }
        return log
    }

    private static func scrub(_ metric: SentryMetric) -> SentryMetric? {
        let texts = metric.attributes.compactMapValues { attribute -> String? in
            if case .string(let text) = attribute { text } else { nil }
        }
        guard let fields = TelemetryScrubber.allowed(metric.name, texts, as: .metric) else { return nil }
        var metric = metric
        metric.attributes = metric.attributes.filter { fields[$0.key] != nil }
        return metric
    }

    private static let placeTag = "place"

    fileprivate static func describe(_ event: Event, as place: String, _ fields: [String: String]) {
        event.tags = fields.merging([placeTag: place]) { _, place in place }
        event.message = SentryMessage(formatted: TelemetryScrubber.title(place, fields))
        event.fingerprint = TelemetryScrubber.fingerprint(place, fields)
        // The package keeps the pictures of the screen only for an error with this part.
        event.exceptions = [Exception(value: TelemetryScrubber.title(place, fields), type: place)]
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
        fileprivate let method: String
        fileprivate let pattern: String
        fileprivate let start = Clock.now

        func finish(response: URLResponse?, error: Error?) {
            let status = (response as? HTTPURLResponse)?.statusCode
            SchoolTelemetry.answered(method: method, pattern: pattern, status: status, error: error, start: start)
            guard let span else { return }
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
        guard receiver != nil, let url = request.url else { return Request(span: nil, method: "", pattern: "") }
        let method = request.httpMethod ?? "GET"
        let pattern = TelemetryScrubber.pattern(route: url.path)
        guard isStarted else { return Request(span: nil, method: method, pattern: pattern) }
        let span = SentrySDK.span?.startChild(
            operation: requestOperation,
            description: "\(method) \(pattern)"
        )
        span?.setData(value: method, key: "http.request.method")
        return Request(span: span, method: method, pattern: pattern)
    }

    /// A screen came to the front. Its requests of the next seconds belong to it.
    static func screen(_ name: String) {
        guard receiver != nil else { return }
        let pattern = TelemetryScrubber.pattern(route: name)
        moment.set { $0.screen = pattern }
        record("screen.open", ["screen": pattern])
        if let megabytes = memoryFootprint() {
            record("memory.footprint", ["screen": pattern], number: megabytes)
        }
        guard isStarted else { return }
        let transaction = SentrySDK.startTransaction(
            name: "screen " + pattern,
            operation: "ui.load",
            bindToScope: true
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { transaction.finish() }
    }

    // MARK: - Errors that a person sees

    /// What happened just before, because many alerts do not know their own cause.
    private struct Moment {
        struct Failure {
            let fields: [String: String]
            let code: String
            let date: Date
        }
        var role: String?
        var screen: String?
        var failure: Failure?
        var exactReport: Date?
        var handInStart: [TelemetryScrubber.HandInKind: Date] = [:]
    }

    /// Requests end on many threads.
    private final class Locked<Value> {
        private let lock = NSLock()
        private var value: Value
        init(_ value: Value) { self.value = value }
        func get() -> Value { lock.withLock { value } }
        func set(_ change: (inout Value) -> Void) { lock.withLock { change(&value) } }
    }

    private static let moment = Locked(Moment())

    /// So long after a failed request, an error on the screen belongs to it. A hand-in waits some seconds for VoiceOver
    /// before it shows its error.
    private static let sameMoment: TimeInterval = 10

    /// Reports that a person sees an error. Offline, cancelled and full phones are no faults and are not reported.
    /// - Parameters:
    ///   - error: Only its domain and number are used, never its words.
    ///   - step: What the person wanted to do, if one screen can show several errors.
    ///   - withRequest: False if the request that failed may not be named.
    ///   - screen: The screen that shows the error. Without it, the file of the caller is the name of the place.
    public static func seen(
        _ place: TelemetryScrubber.Place,
        step: TelemetryScrubber.Step? = nil,
        withRequest: Bool = true,
        error: Error? = nil,
        on screen: AnyObject? = nil,
        file: StaticString = #fileID
    ) {
        let source = TelemetryScrubber.source(screen.map { String(describing: type(of: $0)) } ?? "\(file)")
        var details: [String: String] = [:]
        details["source"] = source
        details["step"] = step?.rawValue
        seen(place, error: error, withRequest: withRequest, details)
    }

    private static func seen(_ place: TelemetryScrubber.Place, error: Error?, withRequest: Bool = true, _ details: [String: String]) {
        guard let receiver else { return }
        let before = moment.get()
        let now = Clock.now
        let failure = before.failure.flatMap { now.timeIntervalSince($0.date) < sameMoment ? $0 : nil }
        let code = error.map(code(of:)) ?? failure?.code ?? TelemetryScrubber.noCode
        guard TelemetryScrubber.isFault(code: code) else { return }

        // A failed hand-in, upload or login is reported where it happens, with its step. The alert after it is the same moment.
        switch place {
        case .handIn, .upload, .login:
            moment.set { $0.exactReport = now }
        case .alert, .screen, .snack:
            if let exact = before.exactReport, now.timeIntervalSince(exact) < sameMoment { return }
        }

        var fields = (withRequest ? failure?.fields ?? [:] : [:]).merging(details) { _, detail in detail }
        fields["code"] = code
        fields["reason"] = TelemetryScrubber.reason(code: code).rawValue
        fields["screen"] = before.screen
        fields["role"] = before.role
        guard let allowed = TelemetryScrubber.allowed(place.rawValue, fields, as: .error) else { return }
        receiver.seen(place.rawValue, allowed)
    }

    private static func code(of error: Error) -> String {
        let error = error as NSError
        return TelemetryScrubber.code(domain: error.domain, code: error.code)
    }

    /// A request got its answer, or none.
    static func answered(method: String, pattern: String, status: Int?, error: Error?, start: Date?) {
        guard receiver != nil else { return }
        let code: String? = if let status {
            status >= 400 ? "HTTP \(status)" : nil
        } else {
            error.map { self.code(of: $0) }
        }
        let fields = ["method": method, "request": pattern, "status": status.map(String.init) ?? "no answer"]
        if let code {
            guard TelemetryScrubber.reason(code: code) != .cancelled else { return }
            moment.set { $0.failure = .init(fields: fields, code: code, date: Clock.now) }
            // An app without a network asks in vain again and again, and that tells nothing.
            guard TelemetryScrubber.isFault(code: code) else { return }
            record("http.failed", fields)
        }
        if let start {
            record("http.duration", fields, number: (Clock.now.timeIntervalSince(start) * 1000).rounded())
        }
    }

    /// A file that is sent in the background does not go through `request`, because it goes on when the app is closed.
    static func requestFailed(_ task: URLSessionTask, error: Error) {
        guard let request = task.originalRequest, let url = request.url else { return }
        let status = (task.response as? HTTPURLResponse)?.statusCode
        let pattern = TelemetryScrubber.pattern(route: url.path)
        answered(method: request.httpMethod ?? "POST", pattern: pattern, status: status, error: error, start: nil)
    }

    // MARK: - Lines of the log and numbers

    /// The list decides if a name is a line, a number or both.
    private static func record(_ name: String, _ fields: [String: String] = [:], number: Double? = nil) {
        guard let receiver else { return }
        var fields = fields
        fields["role"] = moment.get().role
        if let allowed = TelemetryScrubber.allowed(name, fields, as: .log) {
            receiver.log(name, allowed)
        }
        if let allowed = TelemetryScrubber.allowed(name, fields, as: .metric) {
            receiver.metric(name, number: number, allowed)
        }
    }

    /// The app is ready for a person with this role.
    public static func appStarted(role: AppRole, bundle: Bundle = .main) {
        let info = bundle.infoDictionary ?? [:]
        let version = "\(info["CFBundleShortVersionString"] ?? "") (\(info["CFBundleVersion"] ?? ""))"
        moment.set {
            $0.role = switch role {
            case .student: "student"
            case .teacher: "teacher"
            case .parent: "parent"
            }
        }
        record("app.start", ["version": version])
    }

    static func loginDone() {
        record("login.done")
    }

    /// A person who may not log in, or whose login ended, is no fault. That is a log line only.
    public static func loginFailed(
        _ step: TelemetryScrubber.Step,
        error: Error? = nil,
        reason: TelemetryScrubber.Reason? = nil
    ) {
        let code = error.map(code(of:)) ?? TelemetryScrubber.noCode
        let fields = ["step": step.rawValue, "code": code, "reason": (reason ?? TelemetryScrubber.reason(code: code)).rawValue]
        record("login.failed", fields)
        if reason == nil { seen(.login, error: error, fields) }
    }

    public static func handInStarted(_ kind: TelemetryScrubber.HandInKind, bytes: Int? = nil) {
        moment.set { $0.handInStart[kind] = Clock.now }
        record("handin.started", handInFields(kind, bytes))
    }

    static func handInDone(_ kind: TelemetryScrubber.HandInKind, bytes: Int? = nil) {
        record("handin.done", handInFields(kind, bytes))
        if let start = moment.get().handInStart[kind] {
            record("handin.duration", handInFields(kind, bytes), number: Clock.now.timeIntervalSince(start).rounded())
        }
    }

    public static func handInFailed(
        _ kind: TelemetryScrubber.HandInKind,
        step: TelemetryScrubber.Step,
        error: Error?,
        bytes: Int? = nil
    ) {
        let code = error.map(code(of:)) ?? TelemetryScrubber.noCode
        var fields = handInFields(kind, bytes)
        fields["step"] = step.rawValue
        fields["code"] = code
        fields["reason"] = TelemetryScrubber.reason(code: code).rawValue
        record("handin.failed", fields)
        seen(.handIn, error: error, fields)
    }

    private static func handInFields(_ kind: TelemetryScrubber.HandInKind, _ bytes: Int?) -> [String: String] {
        var fields = ["kind": kind.rawValue]
        fields["size"] = bytes.map(TelemetryScrubber.size(bytes:))
        return fields
    }

    /// A file that is not a hand-in, for example for a comment or a message.
    static func uploadFailed(step: TelemetryScrubber.Step, error: Error) {
        seen(.upload, error: error, ["step": step.rawValue])
    }

    static func recordingStopped(seconds: TimeInterval) {
        let length = TelemetryScrubber.length(seconds: seconds)
        record("recording.stopped", ["seconds": length.name])
        record("recording.seconds", number: length.from)
    }

    static func pushRegistered() {
        record("push.registered")
    }

    public static func pushOpened(_ url: URL?) {
        record("push.opened", ["kind": TelemetryScrubber.pushKind(route: url?.path ?? "")])
    }

    /// The memory that the system counts for the app, in megabytes. Above the limit of a phone the system ends the app.
    private static func memoryFootprint() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? (Double(info.phys_footprint) / 1_000_000).rounded() : nil
    }

    // MARK: - Proof

    #if DEBUG
    /// For tests, because each of them starts from nothing.
    static func forgetWhatHappened() {
        moment.set { $0 = Moment() }
    }

    /// True if any picture or recording of the screen could be sent. A test asks this for each environment.
    static func recordsTheScreen(environment: String) -> Bool {
        let options = Options()
        configure(options, dsn: "", environment: environment)
        return options.sessionReplay.sessionSampleRate > 0
            || options.sessionReplay.onErrorSampleRate > 0
            || options.attachScreenshot
            || options.attachViewHierarchy
    }

    /// Makes handled errors, errors that a person sees, each log line, each number and one crash, all with invented private
    /// texts in them, to prove that these are not sent. They go around the first check on purpose, so the last one is tested.
    private static func runTestIfAsked() {
        guard isProof else { return }
        RemoteLogger.shared.logBreadcrumb(route: "/courses/4711/pages/secret-diary-of-anna?user=anna")
        RemoteLogger.shared.logError(name: "Telemetry test", reason: "Anna Exempel anna@example.com homework.pdf course 4711")
        RemoteLogger.shared.logError(name: "Anna Exempel could not open homework.pdf")

        let words = NSError(domain: "com.instructure", code: HttpError.notFound, userInfo: [
            NSLocalizedDescriptionKey: "Anna Exempel could not hand in homework.pdf"
        ])
        // Five tries, which must become one fault.
        for _ in 1...5 { handInFailed(.recording, step: .mediaService, error: words, bytes: 2_500_000) }

        let secret = [
            "name": "Anna Exempel", "kind": "Anna", "reason": "anna@example.com", "request": "/courses/4711/homework.pdf",
            "source": "Anna", "screen": "/courses/4711/pages/diary", "size": "4711"
        ]
        receiver?.seen("alert.shown", secret.merging(["source": "PageEditorView", "code": "HTTP 500"]) { _, right in right })

        let handIn = ["kind": "recording", "size": "1 to 10 MB", "role": "student"]
        let request = ["method": "POST", "request": "/api/v1/courses/{id}/files", "status": "500"]
        let lines: [(String, [String: String])] = [
            ("app.start", ["version": "1.0 (1)", "role": "student"]),
            ("login.done", [:]),
            ("login.failed", ["step": "token", "reason": "server", "code": "HTTP 500"]),
            ("screen.open", ["screen": "/courses/{id}/assignments"]),
            ("http.failed", request),
            ("handin.started", handIn),
            ("handin.done", handIn),
            ("handin.failed", handIn.merging(["step": "submission", "reason": "server", "code": "HTTP 500"]) { $1 }),
            ("recording.stopped", ["seconds": "5 to 30"]),
            ("push.registered", [:]),
            ("push.opened", ["kind": "message"])
        ]
        let numbers: [(String, Double?, [String: String])] = [
            ("screen.open", nil, ["screen": "/courses/{id}/assignments"]),
            ("http.duration", 120, request),
            ("http.failed", nil, request),
            ("memory.footprint", 200, ["screen": "/courses/{id}"]),
            ("handin.duration", 4, handIn),
            ("handin.failed", nil, handIn.merging(["step": "submission", "reason": "server", "code": "HTTP 500"]) { $1 }),
            ("recording.seconds", 30, [:])
        ]
        // Each one comes twice: with the right fields and private ones beside them, and with private ones only.
        for (name, fields) in lines + [("Anna opened homework.pdf", [:])] {
            receiver?.log(name, fields.merging(secret) { right, _ in right })
            receiver?.log(name, secret)
        }
        for (name, number, fields) in numbers + [("anna.homework", 4711, [:])] {
            receiver?.metric(name, number: number, fields.merging(secret) { right, _ in right })
            receiver?.metric(name, number: number, secret)
        }
        screen("/courses/4711/pages/secret-diary-of-anna")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            TelemetryProofScreens.show(from: AppEnvironment.shared.window) {
                handInFailed(.recording, step: .fileUpload, error: words)
            }
        }

        // The package sends lines and numbers after five seconds, and a profile only once a minute.
        DispatchQueue.main.asyncAfter(deadline: .now() + 75) {
            fatalError("Telemetry test crash \"Anna Exempel\" anna@example.com https://example.com/courses/4711 token abcdefgh12345678ijkl")
        }
    }
    #endif
}

/// Where the errors, the lines and the numbers go. Tests have their own.
protocol TelemetryReceiver: AnyObject {
    func seen(_ place: String, _ fields: [String: String])
    func log(_ name: String, _ fields: [String: String])
    /// Without a number it is a count of one.
    func metric(_ name: String, number: Double?, _ fields: [String: String])
}

private final class SentryReceiver: TelemetryReceiver {

    func seen(_ place: String, _ fields: [String: String]) {
        let event = Event(level: .error)
        SchoolTelemetry.describe(event, as: place, fields)
        SentrySDK.capture(event: event)
    }

    func log(_ name: String, _ fields: [String: String]) {
        if name.hasSuffix(".failed") {
            SentrySDK.logger.warn(name, attributes: fields)
        } else {
            SentrySDK.logger.info(name, attributes: fields)
        }
    }

    func metric(_ name: String, number: Double?, _ fields: [String: String]) {
        let attributes = fields.mapValues { $0 as SentryAttributeValue }
        let unit: SentryUnit? = switch name {
        case "http.duration": .millisecond
        case "handin.duration", "recording.seconds": .second
        case "memory.footprint": .megabyte
        default: nil
        }
        if let number {
            SentrySDK.metrics.distribution(name, value: number, options: SentryMetricOptions(unit: unit, attributes: attributes))
        } else {
            SentrySDK.metrics.count(name, value: 1, options: SentryMetricOptions(attributes: attributes))
        }
    }
}
