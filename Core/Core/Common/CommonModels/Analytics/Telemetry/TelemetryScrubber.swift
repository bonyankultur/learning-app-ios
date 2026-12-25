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
        attendance developer_menu template tabs_menu inbox home list details summary webview context_modules smartsearch \
        usage_rights licenses date_details checkpoint_submissions error_reports manageable_courses effective_due_dates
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
        "Failed to update app badge count", "performExpiringActivity was aborted by the OS",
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
