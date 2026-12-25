// Checks the privacy filter of the crash reports. Each build runs it first, and a fault stops the build:
//   swiftc Core/Core/Common/CommonModels/Analytics/Telemetry/TelemetryScrubber.swift scripts/telemetry-check/main.swift -o check && ./check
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

if faults > 0 { fatalError("\(faults) texts were not cleaned") }
print("The privacy filter is right.")
