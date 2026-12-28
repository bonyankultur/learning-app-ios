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

/// Decides what a crash or error report may say. The app is used by children, so nothing that tells who a person is,
/// what they wrote or which class they are in may leave the phone.
///
/// The rule is a list of what is allowed, not of what is forbidden: a part of an address that is not in the list
/// becomes "{id}", and an error text that is not in the list is not sent. This file uses Foundation only, so that
/// scripts/telemetry-check can test it in seconds before each build.
public enum TelemetryScrubber {

    // MARK: - Addresses

    /// `https://host/api/v1/courses/12/pages/my-diary?x=1` becomes `https://host/api/v1/courses/{id}/pages/{id}`.
    public static func pattern(url: String) -> String {
        guard let parts = URLComponents(string: url), let host = parts.host else { return pattern(route: url) }
        return "\(parts.scheme ?? "https")://\(host)" + pattern(route: parts.path)
    }

    /// The same for a path inside the app.
    public static func pattern(route: String) -> String {
        let path = route.prefix { $0 != "?" && $0 != "#" }
        let words = path.split(separator: "/", omittingEmptySubsequences: true).map { part -> String in
            let word = part.lowercased()
            return allowedWords.contains(word) ? word : "{id}"
        }
        return "/" + words.joined(separator: "/")
    }

    private static let allowedWords: Set<String> = Set("""
        api v1 v2 graphql accounts self users courses groups sections assignments submissions quizzes pages wiki modules \
        items files folders discussion_topics announcements calendar calendar_events conversations tabs external_tools \
        permissions features enabled enrollments grades activity_stream brand_variables dashboard dashboard_cards \
        dashboard_positions planner notes overrides todo todos settings custom_data colors profile login oauth2 token auth \
        syllabus conferences search recipients rubric rubrics peer_reviews front_page unread_count observees \
        observer_alerts observer_alert_thresholds alerts environment students entries entry_list read view comments \
        upload outcomes gradebook gradeable_students grading_periods grading_standards late_policy \
        communication_channels notification_preferences pairing_codes terms_of_service help_links account_notifications \
        progress lti_apps launch_definitions sessionless_launch career experience_summary favorites nicknames \
        course_nicknames assignment_groups missing_submissions custom_gradebook_columns media_objects canvadoc_session \
        module_item_sequence web session logout canvas new edit filter frequency custom compose addressbook roles \
        homeroom subject schedule resources important-dates support problem external_url to-do notifications help grades \
        attendance statuses mark_rest developer_menu template tabs_menu inbox home list details summary webview context_modules smartsearch \
        usage_rights licenses date_details checkpoint_submissions error_reports manageable_courses effective_due_dates \
        services kaltura kaltura_session
        """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))

    // MARK: - Errors that the app reports itself

    /// The name of a handled error, or a general name. The reason of an error is never sent, because it can hold
    /// file names, class names and ids.
    public static func errorName(_ name: String) -> String {
        // Which call failed is told by the error's domain and code only.
        if name.range(of: #"^Grading screen load failed: [A-Za-z][A-Za-z0-9_.]{2,80} -?[0-9]{1,9}$"#, options: .regularExpression) != nil { return name }
        if let known = knownErrors.first(where: { name.hasPrefix($0) }) { return known }
        // A system error: its domain and code, for example "NSURLErrorDomain -1009".
        if name.range(of: #"^(?=\S*(?:Domain|Error|\.))[A-Za-z][A-Za-z0-9_.]{2,80} -?[0-9]{1,9}$"#, options: .regularExpression) != nil { return name }
        return "Other error"
    }

    /// The fixed beginnings of the names that the app's own code uses.
    private static let knownErrors = [
        "Backup mark failed", "Failed to update app badge count", "performExpiringActivity was aborted by the OS",
        "performExpiringActivity failed to start", "Background task", "Failed to register background task",
        "Failed to schedule background task", "Invalid presentation state", "CoreData save failed",
        "WebKit process terminated", "Background offline sync failed", "Javascript evaluation failed",
        "File upload failed during submission", "File upload failed", "Failed to schedule local notification",
        "Assignment list load failed", "Failed to get encoded attachment data",
        "Failed to copy shared file to container folder", "Unsupported file type", "Course list loading failed",
        "[ParentSubmissionViewModel] File download failed", "Push registration failed",
        "Studio Offline Sync Failed", "Error scanning video iframes elements",
        "CDCalendarFilterEntry save failed with invalid contextId", "Context created with invalid contextId",
        "Could not create assignment reminder trigger date", "Empty ID decoded from unhandled data",
        "Unexpected Course Tab path format", "Grading screen load failed", "Telemetry test"
    ]

    /// `Routing to: /courses/12 (CourseDetailsView)` becomes `/courses/{id} CourseDetailsView`.
    public static func breadcrumb(_ text: String) -> String? {
        guard let match = text.wholeMatch(of: #/Routing to: (.*) \((.*)\)/#) else { return nil }
        return pattern(url: String(match.1)) + " " + typeName(String(match.2))
    }

    /// The name of a type in the code: letters, digits and the signs of a generic type.
    public static func typeName(_ text: String) -> String {
        text.range(of: #"^[A-Za-z_][A-Za-z0-9_<>., ]{0,120}$"#, options: .regularExpression) == nil ? "Unknown" : text
    }

    // MARK: - Who sends more than errors

    /// The few adults who test the app. Lines, numbers and profiles come from them only. Any other environment, an unknown
    /// one and none at all say no.
    public static func isForTesters(environment: String?) -> Bool {
        environment == "owner-test"
    }

    // MARK: - Pictures of the screen

    /// A replay is a row of pictures of the screen from the seconds before an error, with all contents covered.
    /// Only the few adults who test the app may send one. Take this out before real pupils use the app: their screens
    /// must never be recorded, covered or not. Any other environment, an unknown one and none at all say no.
    ///
    /// The package knows some texts by the names that Apple gives to its own types, and those change. So a new iOS says no
    /// too, until the proof ran on it: see "crash report" in ios-simulator-run.yml.
    public static func mayRecordTheScreen(environment: String?, system: Int) -> Bool {
        isForTesters(environment: environment) && provenSystems.contains(system)
    }

    private static let provenSystems: Set<Int> = [26]

    /// Each view with one of these words in the name of its type is covered as a whole, with all that is in it. So all
    /// screens of SwiftUI are one covered area, and no text can come through when Apple gives its parts new names.
    /// What is left to see is where the bars, the rows and the buttons were.
    public static let coveredViews = [
        "HostingView", "HostingCell", "Web", "PDF", "Player", "Camera", "Capture", "Scanner", "Record", "Editor", "Login",
        "Label", "Text", "Image", "Field", "Button", "Bar", "Cell", "HeaderFooter", "Segment", "Picker", "Alert", "Menu",
        "Chart", "Canvas", "Lottie", "Snapshot", "Replicant", "Portal", "Badge", "Avatar", "Remote", "Keyboard"
    ]

    // MARK: - Texts of the system, for example why the app crashed

    /// The system's own sentence about a crash, or "Other error". Any code can write such a text, and it can hold the name
    /// of a person without quotation marks. So only the part that is a known sentence is sent, and nothing around it.
    public static func crashReason(_ text: String) -> String {
        let cleaned = Self.text(text)
        for sentence in knownSentences {
            if let range = cleaned.range(of: sentence, options: .regularExpression) { return String(cleaned[range]) }
        }
        return "Other error"
    }

    /// The first one that fits counts, so the general ones are at the end.
    private static let knownSentences = [
        // Swift
        #"Unexpectedly found nil while (?:implicitly )?unwrapping an Optional value"#,
        #"(?:Negative )?(?:Array i|I)ndex (?:is )?out of (?:range|bounds)"#,
        "Can't (?:remove|form|take|advance|convert) [a-z ]{3,60}", "Range requires lowerBound <= upperBound", "Division by zero",
        "Arithmetic (?:overflow|operation)", "Not enough bits to represent the passed value", "Duplicate keys of type",
        "Dictionary literal contains duplicate keys", "Could not cast value of type",
        "Attempted to read an unowned reference but (?:the )?object", "Simultaneous accesses to", "Incorrect actor executor assumption",
        "SWIFT TASK CONTINUATION MISUSE", "No ObservableObject of type",
        // Objective-C and the packages of the system
        #"(?:[-+]\[[A-Za-z_][A-Za-z0-9_.]{1,80} [A-Za-z0-9_:]{1,80}\]: )?unrecognized selector sent to (?:instance|class)"#,
        #"index \S{1,10} beyond bounds"#, "attempt to insert nil object", "object cannot be nil", "was mutated while being enumerated",
        "[Ii]nvalid number of (?:rows|items|sections)", "attempt to (?:insert|delete|move|perform) [a-z ]{3,40}",
        "Application tried to present", "must (?:only )?be used from (?:the )?main thread",
        "Modifications to the layout engine must not be performed from a background thread",
        "this class is not key value coding-compliant", "BUG IN CLIENT OF [A-Z]{3,30}", "BUG IN LIB[A-Z]{3,30}",
        "Unable to activate constraint", "CoreData could not fulfill a fault", "An instance of NSManagedObjectContext",
        // Sentry's own words for a crash of the memory, a hang and an end by the system
        #"Attempted to dereference (?:null|garbage) pointer"#, "Stack overflow", "App hanging [a-z ]{0,30}",
        "The OS watchdog terminated your app", "KERN_[A-Z_]{3,40}", "EXC_[A-Z_]{3,40}", "MX[A-Za-z]{3,40}",
        #"Exception \S{1,5}, Code \S{1,5}, Subcode \S{1,5}"#, #"\bSIG[A-Z]{2,6}\b"#,
        "Precondition failed", "Assertion failed", "[Ff]atal error"
    ]

    /// Removes quoted texts, addresses, e-mails, ids, tokens and numbers. What is left is the system's own sentence.
    public static func text(_ text: String) -> String {
        var result = String(text.prefix(600))
        for (expression, replacement) in [
            (#""[^"\n]*""#, "{text}"), (#"“[^”\n]*”"#, "{text}"), (#"(?<![A-Za-z0-9])'[^'\n]*'"#, "{text}"), (#"`[^`\n]*`"#, "{text}"),
            (#"[A-Za-z][A-Za-z0-9+.-]*://\S+"#, "{url}"),
            (#"\S+@\S+"#, "{email}"),
            (#"(?i)\bbearer\s+\S+"#, "{token}"),
            (#"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}"#, "{id}"),
            (#"(?<![A-Za-z0-9])(?=[A-Za-z0-9_~+/=-]*[0-9])[A-Za-z0-9_~+/=-]{16,}"#, "{token}"),
            (#"(?<![A-Za-z0-9_])/(?:[^\s/]+/)+[^\s/:]*"#, "{path}"),
            (#"(?<![A-Za-z0-9_])[0-9]{2,}(?![A-Za-z_])"#, "{n}")
        ] {
            result = result.replacingOccurrences(of: expression, with: replacement, options: .regularExpression)
        }
        return result
    }
}

// MARK: - The one list of names and fields

/// All errors that a person sees, all lines of the log and all numbers are on this list, and nothing else is sent. A name
/// that is an error, a line and a number at once has one entry, so its fields and its codes can not differ.
extension TelemetryScrubber {

    /// How a name is sent.
    public enum Signal: CaseIterable {
        /// A report about an error that a person saw. The app never sends the words that the person read.
        case error
        case log
        case metric
    }

    /// Where a person saw an error.
    public enum Place: String, CaseIterable {
        case handIn = "handin.failed"
        case upload = "upload.failed"
        case login = "login.failed"
        /// A screen that could not load.
        case screen = "screen.failed"
        case alert = "alert.shown"
        /// A short line at the bottom of the screen.
        case snack = "snack.shown"
    }

    /// What was handed in. Any file with sound or video is a recording.
    public enum HandInKind: String, CaseIterable {
        case text, recording, photo, file
        /// A link, or work from another tool.
        case other

        public init(fileExtension: String) {
            switch fileExtension.lowercased() {
            case "m4a", "mp3", "wav", "aac", "caf", "aiff", "ogg", "mp4", "m4v", "mov", "webm": self = .recording
            case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tiff": self = .photo
            default: self = .file
            }
        }
    }

    /// The part of the work that failed.
    public enum Step: String, CaseIterable {
        case mediaService = "media service"
        case uploadAddress = "upload address"
        case fileUpload = "file upload"
        case submission
        /// The files arrived, but the server did not say that the work is handed in.
        case confirmation
        case loginPage = "login page"
        case token
        case setup
        case attendanceList = "attendance list"
        /// The teacher may not mark this group.
        case attendanceRight = "attendance right"
        case attendanceMark = "attendance mark"
        case attendanceRest = "attendance rest"
        case attendanceContacts = "attendance contacts"
        /// The way into the attendance tool: Canvas gives the address of the server and a link, its page has a form, and the
        /// tool takes the form.
        case attendanceAddress = "attendance address"
        case attendanceLaunch = "attendance launch"
        case attendancePage = "attendance page"
        case attendanceLogin = "attendance login"
    }

    /// Why it failed.
    public enum Reason: String, CaseIterable {
        case offline, cancelled, timeout, refused, server, file, other
        case notFound = "not found"
        case badRequest = "bad request"
        /// The server does not know the login any more, so the person must log in again.
        case sessionEnded = "session ended"
    }

    private struct Entry {
        let signals: Set<Signal>
        let fields: [String: Rule]
    }

    private static let list: [String: Entry] = [
        "app.start": Entry(signals: [.log], fields: ["version": .version]),
        "login.done": Entry(signals: [.log], fields: [:]),
        "login.failed": Entry(signals: [.error, .log], fields: failure),
        "screen.open": Entry(signals: [.log, .metric], fields: ["screen": .route]),
        "screen.failed": Entry(signals: [.error], fields: failure),
        "alert.shown": Entry(signals: [.error], fields: failure),
        "snack.shown": Entry(signals: [.error], fields: failure),
        "http.failed": Entry(signals: [.log, .metric], fields: request),
        "http.duration": Entry(signals: [.metric], fields: request),
        "handin.started": Entry(signals: [.log], fields: handIn),
        "handin.done": Entry(signals: [.log], fields: handIn),
        "handin.duration": Entry(signals: [.metric], fields: handIn),
        "handin.failed": Entry(signals: [.error, .log, .metric], fields: failure.merging(handIn) { rule, _ in rule }),
        "upload.failed": Entry(signals: [.error], fields: failure),
        "recording.stopped": Entry(signals: [.log], fields: ["seconds": .oneOf(Set(lengths.map(\.name)))]),
        "recording.seconds": Entry(signals: [.metric], fields: [:]),
        "memory.footprint": Entry(signals: [.metric], fields: ["screen": .route]),
        "push.registered": Entry(signals: [.log], fields: [:]),
        "push.opened": Entry(signals: [.log], fields: ["kind": .oneOf(Set(pushKinds.map(\.kind) + ["other"]))])
    ]

    private static let request: [String: Rule] = ["method": .method, "request": .route, "status": .status]

    private static let handIn: [String: Rule] = [
        "kind": .oneOf(Set(HandInKind.allCases.map(\.rawValue))),
        "size": .oneOf(Set(sizes.map(\.name)))
    ]

    private static let failure: [String: Rule] = request.merging([
        "code": .code,
        "reason": .oneOf(Set(Reason.allCases.map(\.rawValue))),
        "step": .oneOf(Set(Step.allCases.map(\.rawValue))),
        "source": .oneOf(knownSources),
        "screen": .route
    ]) { rule, _ in rule }

    /// Each name may also say whose view of the app it was.
    private static let role = Rule.oneOf(["student", "teacher", "parent"])

    /// What the crash package adds to each line and number itself: the build, the kind of phone, and the random number of
    /// the installation.
    private static let packageRules: [String: Rule] = [
        "sentry.sdk.name": .packageText, "sentry.sdk.version": .packageText, "sentry.environment": .packageText,
        "sentry.release": .packageText, "os.name": .packageText, "os.version": .packageText, "device.brand": .packageText,
        "device.model": .packageText, "device.family": .packageText, "user.id": .randomNumber
    ]

    /// The fields that may be sent, or nil if the name is not on the list for this signal.
    public static func allowed(_ name: String, _ fields: [String: String], as signal: Signal) -> [String: String]? {
        guard let entry = list[name], entry.signals.contains(signal) else { return nil }
        return fields.filter { key, value in
            let rule = key == "role" ? role : entry.fields[key] ?? (signal == .error ? nil : packageRules[key])
            return rule?.allows(value) == true
        }
    }

    /// `handin.failed recording, media service: HTTP 404`
    public static func title(_ name: String, _ fields: [String: String]) -> String {
        ([name] + [whereItWas(fields).joined(separator: ", ")].filter { !$0.isEmpty }).joined(separator: " ")
            + ": " + (fields["code"] ?? noCode)
    }

    /// The same place with the same code is one fault, no matter how often a person tries again.
    public static func fingerprint(_ name: String, _ fields: [String: String]) -> [String] {
        [name] + whereItWas(fields) + [fields["code"] ?? noCode]
    }

    private static func whereItWas(_ fields: [String: String]) -> [String] {
        let parts = [fields["kind"], fields["step"], fields["source"]].compactMap { $0 }
        return parts.isEmpty ? [fields["screen"]].compactMap { $0 } : parts
    }

    /// `Core/PageEditorView.swift` and `CoreHostingController<PageEditorView>` become `PageEditorView`.
    public static func source(_ name: String) -> String? {
        let file = name.split(separator: "/").last?.split(separator: ".").first.map(String.init) ?? ""
        let inner = file.split(separator: "<").last.map { String($0.prefix { $0 != ">" && $0 != "," }) } ?? ""
        return knownSources.contains(inner) ? inner : nil
    }

    /// The files and screens in the code that show errors.
    private static let knownSources: Set<String> = Set("""
        AccountNotificationDetailsViewController ActivityStreamViewController AddStudentController \
        AnnouncementListViewController ArcSubmissionViewController AssignmentAssigneePicker AssignmentEditorView \
        AssignmentListScreen ContextCardView GroupContextCardView ProfileSettingsViewController SubmissionBreakdownView \
        TeacherSubmissionBreakdownView \
        AssignmentRemindersViewModel AttendanceRowViewModel AttendanceViewModel AudioPickerViewModel \
        AudioPlayerViewController AudioRecorderViewController CalendarEventDetailsScreen \
        CalendarEventDetailsViewController CalendarToDoDetailsScreen ComposeMessageViewModel \
        ConferenceListViewController CoreWebViewContentErrorView CourseDetailsViewController \
        EmergencyContactsViewModel CourseInvitationCardView CourseListViewController \
        CourseNavigationViewController CustomizeCourseView DashboardViewController DiscussionDetailsViewController \
        DiscussionListViewController DiscussionReplyViewController EditCalendarEventScreen EditCalendarToDoScreen \
        FileDetailsViewController FileEditorView FileListViewController FilePickerViewController \
        FileViewerWebViewController GradeStatusView GroupNavigationViewController HideGradesViewController \
        InboxSettingsView LTITools LTIViewController LoginUsePolicy LoginUsePolicyViewModel LoginWebViewController \
        ModuleFilePermissionEditorView ModuleItemDetailsViewController ModuleListViewController \
        NotificationCategoriesViewController ObserverAlertListViewController PDFViewerViewController \
        PageDetailsViewController PageEditorView PageListViewController PairWithObserverViewController \
        ParentAssignmentDetailsViewController \
        ParentSubmissionViewController ParentSubmissionViewModel PeopleListViewController PlannerListViewController \
        PostGradesViewController PrivacySettingsViewModel QuizListViewController RubricViewController RubricsViewModel \
        SideMenuHeaderView SpeedGraderSubmissionGradesView StudentAssignmentDetailsViewController \
        StudentDetailsViewController StudentListViewController SubmissionCommentListView \
        SubmissionCommentsViewController SubmissionDetailsViewController SyllabusEditorView SyllabusViewController \
        TeacherQuizEditorView TeacherQuizEditorViewModelLive TextSubmissionViewController ToDoWidgetListViewModel \
        TodoListViewController TodoListViewModel UrlSubmissionViewController
        """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))
}

// MARK: - Codes of errors

extension TelemetryScrubber {

    static let noCode = "no code"

    /// The code of an error: a status of the server, or a system domain with its number. The words of an error are never used.
    public static func code(domain: String, code: Int) -> String {
        switch (domain, code) {
        // Canvas turns a status into its own numbers, see HttpError.
        case ("com.instructure", 1000), ("Core.APIError", 0): "HTTP 401"
        case ("com.instructure", 1001): "HTTP 403"
        case ("com.instructure", 1002): "HTTP 404"
        case ("com.instructure", 1003): "HTTP 400"
        case ("com.instructure", 2000): "HTTP error"
        case ("com.instructure", _): "message of the app"
        default: knownDomains.contains(domain) && abs(code) < 1_000_000 ? "\(domain) \(code)" : "other error"
        }
    }

    private static let knownDomains: Set<String> = [
        "NSURLErrorDomain", "NSCocoaErrorDomain", "NSPOSIXErrorDomain", "NSOSStatusErrorDomain", "AVFoundationErrorDomain",
        "WKErrorDomain", "WebKitErrorDomain", "PHPhotosErrorDomain", "NSItemProviderErrorDomain", "kCFErrorDomainCFNetwork",
        "com.instructure.canvas", "Core.APIError", "Core.APIAsyncError", "Core.FileUploaderError"
    ]

    static func isCode(_ text: String) -> Bool {
        if [noCode, "HTTP error", "message of the app", "other error"].contains(text) { return true }
        if text.range(of: #"^HTTP [1-5][0-9]{2}\z"#, options: .regularExpression) != nil { return true }
        let parts = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        return parts.count == 2 && knownDomains.contains(parts[0])
            && parts[1].range(of: #"^-?[0-9]{1,6}\z"#, options: .regularExpression) != nil
    }

    /// No fault of the app or the server: the phone is offline or full, or the person stopped it.
    /// A server that does not answer in time is a fault, because we want to know when our server is slow.
    ///
    /// A line that breaks is no fault either, with one exception: the mark of a student in the attendance is lost then, and nothing sends it
    /// again by itself.
    public static func isFault(code: String, step: Step? = nil) -> Bool {
        if code == "NSURLErrorDomain -1005", step == .attendanceMark || step == .attendanceRest { return true }
        return !offlineCodes.contains(code) && !cancelledCodes.contains(code) && code != "NSCocoaErrorDomain 13"
    }

    private static let offlineCodes: Set<String> = [
        "NSURLErrorDomain -1009", "NSURLErrorDomain -1005", "NSURLErrorDomain -1018", "NSURLErrorDomain -1020"
    ]
    private static let cancelledCodes: Set<String> = [
        "NSURLErrorDomain -999", "NSCocoaErrorDomain 3072", "WebKitErrorDomain 102"
    ]

    public static func reason(code: String) -> Reason {
        switch code {
        case _ where offlineCodes.contains(code): .offline
        case _ where cancelledCodes.contains(code): .cancelled
        case "NSURLErrorDomain -1001": .timeout
        case "HTTP 401", "HTTP 403": .refused
        case "HTTP 404": .notFound
        case "HTTP 400", "HTTP 422": .badRequest
        case _ where code.hasPrefix("HTTP"), _ where code.hasPrefix("NSURLErrorDomain"): .server
        case _ where code.hasPrefix("NSCocoaErrorDomain"): .file
        default: .other
        }
    }
}

// MARK: - Sizes and kinds in a few fixed steps

extension TelemetryScrubber {

    private static let sizes: [(from: Int, name: String)] = [
        (0, "under 1 MB"), (1_000_000, "1 to 10 MB"), (10_000_000, "10 to 100 MB"), (100_000_000, "over 100 MB")
    ]

    public static func size(bytes: Int) -> String {
        (sizes.last { $0.from <= bytes } ?? sizes[0]).name
    }

    private static let lengths: [(from: Double, name: String)] = [
        (0, "under 5"), (5, "5 to 30"), (30, "30 to 120"), (120, "120 to 600"), (600, "600 or more")
    ]

    /// The exact length could tell which recording it is, so the line and the number both have steps.
    public static func length(seconds: Double) -> (from: Double, name: String) {
        lengths.last { $0.from <= seconds } ?? lengths[0]
    }

    /// The first word that is in the address decides, so a submission is found before its assignment.
    private static let pushKinds: [(word: String, kind: String)] = [
        ("conversations", "message"), ("announcements", "announcement"), ("discussion_topics", "discussion"),
        ("submissions", "submission"), ("quizzes", "quiz"), ("assignments", "assignment"), ("calendar_events", "calendar"),
        ("calendar", "calendar"), ("grades", "grades"), ("pages", "page"), ("files", "file"), ("courses", "course")
    ]

    public static func pushKind(route: String) -> String {
        let words = pattern(route: route).split(separator: "/").map(String.init)
        return pushKinds.first { words.contains($0.word) }?.kind ?? "other"
    }
}

// MARK: - What a value may be

private enum Rule {
    case oneOf(Set<String>)
    /// An address in which each unknown part is already "{id}".
    case route
    case method, status, code, version, packageText, randomNumber

    func allows(_ value: String) -> Bool {
        switch self {
        case .oneOf(let values): values.contains(value)
        case .route: value.count <= 200 && TelemetryScrubber.pattern(route: value) == value
        case .method: ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD"].contains(value)
        case .status: value == "no answer" || matches(value, #"[1-5][0-9]{2}"#)
        case .code: TelemetryScrubber.isCode(value)
        case .version: matches(value, #"[0-9]{1,4}(\.[0-9]{1,4}){0,3} \([0-9.]{1,12}\)"#)
        case .packageText: matches(value, #"[A-Za-z0-9.,@+_() -]{1,100}"#)
        case .randomNumber: matches(value, #"[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}"#)
        }
    }

    /// The whole value must match. "$" alone would also accept a line break at the end.
    private func matches(_ value: String, _ expression: String) -> Bool {
        value.range(of: "^(?:" + expression + ")\\z", options: .regularExpression) != nil
    }
}
