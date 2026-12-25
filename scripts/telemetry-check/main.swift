// Checks the privacy filter of the crash reports. Each build runs it first, and a fault stops the build:
//   swiftc Core/Core/Common/CommonModels/Analytics/Telemetry/TelemetryScrubber.swift scripts/telemetry-check/main.swift -o check && ./check
import Foundation

var faults = 0

func expect(_ result: String?, _ expected: String?, line: Int = #line) {
    guard result != expected else { return }
    faults += 1
    print("line \(line): got \(result ?? "nil"), expected \(expected ?? "nil")")
}

typealias S = TelemetryScrubber

// Addresses: only known words stay.
expect(S.pattern(url: "https://school.test/api/v1/courses/12/pages/annas-diary?user=anna#x"), "https://school.test/api/v1/courses/{id}/pages/{id}")
expect(S.pattern(url: "https://anna:secret@school.test:8462/api/v1/users/self"), "https://school.test/api/v1/users/self")
expect(S.pattern(route: "/courses/7~4711/files/99/homework.pdf"), "/courses/{id}/files/{id}/{id}")
expect(S.pattern(route: "/conversations/3?with=Anna"), "/conversations/{id}")
expect(S.pattern(route: "Anna Exempel"), "/{id}")
expect(S.pattern(route: "/courses/%C3%A5sa"), "/courses/{id}")

// Errors: only fixed names and system codes stay.
expect(S.errorName("Background task com.school.sync expired."), "Background task")
expect(S.errorName("NSURLErrorDomain -1009"), "NSURLErrorDomain -1009")
expect(S.errorName("Anna could not open homework.pdf"), "Other error")
expect(S.errorName("Anna 12"), "Other error")
expect(S.errorName("Grading screen load failed: NSCocoaErrorDomain 4865"), "Grading screen load failed: NSCocoaErrorDomain 4865")
expect(S.errorName("Grading screen load failed: Anna homework.pdf"), "Grading screen load failed")

// Routes in the app.
expect(S.breadcrumb("Routing to: /courses/12/pages/annas-diary (PageDetailsViewController)"), "/courses/{id}/pages/{id} PageDetailsViewController")
expect(S.breadcrumb("Routing to: /tabs/dashboard (Anna’s page!)"), "/tabs/dashboard Unknown")
expect(S.breadcrumb("Anna opened homework.pdf"), nil)

// Texts of the system.
expect(S.text("Fatal error: Unexpectedly found nil while unwrapping an Optional value"), "Fatal error: Unexpectedly found nil while unwrapping an Optional value")
expect(S.text("Cannot open \"homework Anna.pdf\" for anna@example.com"), "Cannot open {text} for {email}")
expect(S.text("GET https://school.test/courses/12?token=abc failed 404"), "GET {url} failed {n}")
expect(S.text("token 7~abcdefghijklmnop1234 and Bearer xyz"), "token {token} and {token}")
expect(S.text("user 6F9619FF-8B86-D011-B42D-00CF4FC964FF, id 4711"), "user {id}, id {n}")
expect(S.text("no file at /var/mobile/Documents/Anna/homework.pdf"), "no file at {path}")

// Why the app crashed: only known sentences stay, and no name without quotation marks.
expect(S.crashReason("Anna Exempel could not open the homework"), "Other error")
expect(S.crashReason("Fatal error: Anna Exempel has no course"), "Fatal error")
expect(S.crashReason("Student/Page.swift:12: Fatal error: Index out of range"), "Index out of range")
expect(S.crashReason("Fatal error: Unexpectedly found nil while unwrapping an Optional value"), "Unexpectedly found nil while unwrapping an Optional value")
expect(S.crashReason("*** -[__NSArrayM objectAtIndex:]: index 12 beyond bounds [0 .. 4]"), "index {n} beyond bounds")
expect(S.crashReason("-[Student.CourseCell setTitle:]: unrecognized selector sent to instance 0x10"), "-[Student.CourseCell setTitle:]: unrecognized selector sent to instance")
expect(S.crashReason("Attempted to dereference garbage pointer at 0x10. Anna"), "Attempted to dereference garbage pointer")
expect(S.crashReason("App hanging for at least 2000 ms."), "App hanging for at least ")

// The one list. A name that is not on it is dropped, and so is each field and each value.
func allowed(_ name: String, _ fields: [String: String], as signal: S.Signal) -> String? {
    S.allowed(name, fields, as: signal)?.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
}
let secret = [
    "name": "Anna Exempel", "kind": "Anna", "reason": "anna@example.com", "request": "/courses/4711/files/homework.pdf",
    "screen": "/courses/4711", "source": "Anna", "size": "4711", "status": "Anna", "code": "Anna 4711", "step": "homework.pdf",
    "seconds": "4711", "role": "Anna", "version": "Anna", "method": "Anna", "user.id": "anna", "user.name": "Anna", "user.email": "anna@example.com"
]
let names = [
    "app.start", "login.done", "login.failed", "screen.open", "screen.failed", "alert.shown", "snack.shown", "http.failed", "http.duration",
    "handin.started", "handin.done", "handin.duration", "handin.failed", "upload.failed", "recording.stopped", "recording.seconds",
    "memory.footprint", "push.registered", "push.opened"
]
for name in names {
    let results = S.Signal.allCases.compactMap { allowed(name, secret, as: $0) }
    expect(results.isEmpty ? "not on the list" : results.joined(), "")
}
for signal in S.Signal.allCases {
    expect(allowed("Anna opened homework.pdf", [:], as: signal), nil)
    expect(allowed("handin.failed ", [:], as: signal), nil)
    // The same name has the same fields everywhere.
    let fields = [
        "kind": "recording", "size": "1 to 10 MB", "step": "media service", "code": "HTTP 404", "reason": "not found", "role": "student",
        "name": "Anna", "request": "/api/v1/services/kaltura_session", "status": "404", "method": "POST"
    ]
    expect(
        allowed("handin.failed", fields, as: signal),
        "code=HTTP 404 kind=recording method=POST reason=not found request=/api/v1/services/kaltura_session role=student size=1 to 10 MB status=404 step=media service"
    )
}
expect(allowed("login.done", [:], as: .error), nil)
expect(allowed("handin.started", ["kind": "text"], as: .metric), nil)
expect(allowed("memory.footprint", ["screen": "/courses/{id}"], as: .log), nil)
expect(allowed("app.start", ["version": "0.12.1 (47)", "role": "parent"], as: .log), "role=parent version=0.12.1 (47)")
expect(allowed("app.start", ["version": "0.12 (47)\n"], as: .log), "")
expect(allowed("push.opened", ["kind": "message"], as: .log), "kind=message")
expect(allowed("push.opened", ["kind": "photo"], as: .log), "")
expect(allowed("http.failed", ["status": "no answer", "method": "GET", "request": "/courses/{id}/pages/{id}"], as: .metric), "method=GET request=/courses/{id}/pages/{id} status=no answer")
expect(allowed("http.failed", ["request": "/courses/{id}?user=anna"], as: .log), "")
expect(allowed("http.failed", ["request": "https://anna.test/courses"], as: .log), "")

// The package's own fields: the kind of phone and a random number, but never a person.
expect(allowed("login.done", ["user.id": "6F9619FF-8B86-D011-B42D-00CF4FC964FF", "device.model": "iPhone17,3"], as: .log), "device.model=iPhone17,3 user.id=6F9619FF-8B86-D011-B42D-00CF4FC964FF")
expect(allowed("alert.shown", ["user.id": "6F9619FF-8B86-D011-B42D-00CF4FC964FF"], as: .error), "")
expect(allowed("login.done", ["sentry.message.template": "Anna"], as: .log), "")

// Codes: a status or a known system domain with its number.
expect(S.code(domain: "com.instructure", code: 1002), "HTTP 404")
expect(S.code(domain: "com.instructure", code: 4711), "message of the app")
expect(S.code(domain: "NSURLErrorDomain", code: -1001), "NSURLErrorDomain -1001")
expect(S.code(domain: "Anna", code: 1), "other error")
expect(S.code(domain: "NSCocoaErrorDomain", code: 47_114_711), "other error")
expect(S.isFault(code: "NSURLErrorDomain -1009") ? "fault" : "no fault", "no fault")
expect(S.isFault(code: "NSURLErrorDomain -999") ? "fault" : "no fault", "no fault")
expect(S.isFault(code: "NSURLErrorDomain -1001") ? "fault" : "no fault", "fault")
expect(S.reason(code: "HTTP 503").rawValue, "server")
expect(S.reason(code: "NSURLErrorDomain -1009").rawValue, "offline")

// What Sentry shows and how it groups.
let failed = ["kind": "recording", "step": "media service", "code": "HTTP 404", "status": "404", "screen": "/courses/{id}"]
expect(S.title("handin.failed", failed), "handin.failed recording, media service: HTTP 404")
expect(S.title("screen.failed", ["screen": "/courses/{id}"]), "screen.failed /courses/{id}: no code")
expect(S.fingerprint("handin.failed", failed).joined(separator: "|"), "handin.failed|recording|media service|HTTP 404")
expect(S.source("CoreHostingController<PageEditorView>"), "PageEditorView")
expect(S.source("Core/PageEditorView.swift"), "PageEditorView")
expect(S.source("Core/AnnasDiary.swift"), nil)
expect(S.pushKind(route: "/courses/4711/assignments/12/submissions/3"), "submission")
expect(S.pushKind(route: "/anna"), "other")
expect(allowed("screen.failed", ["step": "attendance login", "source": "AttendanceViewModel", "code": "HTTP 500"], as: .error), "code=HTTP 500 source=AttendanceViewModel step=attendance login")
expect(S.length(seconds: 29).name + " " + S.size(bytes: 47_114_711), "5 to 30 10 to 100 MB")

// Lines, numbers and profiles come from the testers only. Pictures of the screen: only for the adults who test, and only on an iOS that the proof ran on.
for environment in ["development", "production", "proof", "Owner-test", "owner-test ", "owner-test\n", "", nil] {
    expect(S.isForTesters(environment: environment) ? "a tester: \(environment ?? "nil")" : "no", "no")
    expect(S.mayRecordTheScreen(environment: environment, system: 26) ? "may record \(environment ?? "nil")" : "no", "no")
}
expect(S.mayRecordTheScreen(environment: "owner-test", system: 26) ? "yes" : "no", "yes")
expect(S.mayRecordTheScreen(environment: "owner-test", system: 99) ? "yes" : "no", "no")
for view in ["HostingView", "Web", "PDF", "Player", "Camera", "Editor", "Login", "Label", "Text", "Image", "Field", "Button", "Bar", "Cell"] {
    expect(S.coveredViews.contains(view) ? view : nil, view)
}

// Only these lines set what a replay holds, and never without an error.
let settings = (try? String(contentsOfFile: "Core/Core/Common/CommonModels/Analytics/Telemetry/SchoolTelemetry.swift", encoding: .utf8)) ?? ""
for (word, line) in [
    ("sessionReplay.sessionSampleRate =", "        options.sessionReplay.sessionSampleRate = 0"),
    ("sessionReplay.onErrorSampleRate =", "        options.sessionReplay.onErrorSampleRate = Extra.replays.isOn(environment: environment) && mayRecord ? 1 : 0"),
    ("enableLogs =", "        options.enableLogs = Extra.logs.isOn(environment: environment)"),
    ("let sendsMetrics =", "        let sendsMetrics = Extra.metrics.isOn(environment: environment)"),
    ("case .replays:", "            case .replays: false"),
    ("let mayRecord =", "        let mayRecord = TelemetryScrubber.mayRecordTheScreen(environment: environment, system: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)"),
    ("maskAllText =", "        replay.maskAllText = true"),
    ("maskAllImages =", "        replay.maskAllImages = true"),
    ("unmaskedViewClasses =", "        replay.unmaskedViewClasses = []"),
    ("networkDetailAllowUrls =", "        replay.networkDetailAllowUrls = []"),
    ("TouchTracking()", "        SentrySDK.replay.pauseTouchTracking()"),
    ("attachScreenshot =", "        options.attachScreenshot = false"),
    ("attachViewHierarchy =", "        options.attachViewHierarchy = false")
] {
    expect(settings.split(separator: "\n").filter { $0.contains(word) }.joined(separator: "|"), line)
}

if faults > 0 {
    print("\(faults) checks of the privacy filter failed")
    exit(1)
}
print("The privacy filter is right.")
