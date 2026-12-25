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

import Combine
import Foundation
import UserNotifications

/// The kinds of push that the school's server sends. The raw value is the category in the push.
///
/// The server writes the whole text. The phone's own setting decides if a locked screen shows it, so the app adds nothing here.
enum PushNotice: String, CaseIterable {
    case result
    case comment
    case message
    case classNews = "class_news"
    case schoolNews = "school_news"
    case task
    case handIn = "hand_in"

    static var categories: Set<UNNotificationCategory> {
        Set(allCases.map { UNNotificationCategory(identifier: $0.rawValue, actions: [], intentIdentifiers: [], options: []) })
    }
}

/// Whose notice it is. One phone can hold the accounts of a whole family, and a page must not open for the wrong person.
///
/// A notice of the phone itself names the account. A push holds no number of a person. It has the number of the account's push channel, which the server gave when the phone registered.
public enum PushNoticeOwner: Equatable {
    case shownPerson
    case otherAccount(LoginSession)
    /// The person has logged out here, so there is nothing to open.
    case notOnThisPhone

    static let channelsKey = "PushNoticeOwner.channels"
    static let accountKey = "PushNoticeOwner.account"

    /// - parameters:
    ///   - shown: The account on the screen, or nil on the login page.
    public init(
        userInfo: [AnyHashable: Any],
        shown: LoginSession?,
        sessions: Set<LoginSession> = LoginSession.sessions,
        defaults: UserDefaults = .standard
    ) {
        let account = userInfo[Self.accountKey] as? String
        let channel = userInfo["channel"] as? String
        // The phone's own reminders name neither. They open as before.
        guard account != nil || channel != nil else {
            self = .shownPerson
            return
        }
        let owner = account ?? channel.flatMap { defaults.dictionary(forKey: Self.channelsKey)?[$0] as? String }
        if let shown, shown.uniqueID == owner {
            self = .shownPerson
        } else {
            self = sessions.first { $0.uniqueID == owner }.map { .otherAccount($0) } ?? .notOnThisPhone
        }
    }

    static func remember(channel: String, of session: LoginSession, defaults: UserDefaults = .standard) {
        var channels = defaults.dictionary(forKey: channelsKey) ?? [:]
        channels[channel] = session.uniqueID
        defaults.set(channels, forKey: channelsKey)
    }
}

/// Makes the address of a push into one that the shown view can open.
public final class PushNoticeAddress {

    /// One of the parent's own children who has the work of a push.
    public struct Child: Equatable {
        public let name: String
        public let page: URL
    }

    private let api: API
    private let app: AppEnvironment.App?
    private var subscription: AnyCancellable?

    public init(env: AppEnvironment) {
        self.api = env.api
        self.app = env.app
    }

    /// - parameters:
    ///   - choose: Gets the children if the push fits more than one of them. `completion` then gets no call.
    ///   - completion: Gets nil if no right page is known. A guardian must not see the page of another child instead.
    public func resolve(_ url: URL, choose: @escaping ([Child]) -> Void = { _ in }, completion: @escaping (URL?) -> Void) {
        // Only the parent's view has a page for school news. The others show it on their first page.
        if url.path.hasPrefix("/accounts/self/account_notifications/"), app != .parent {
            return completion(URL(string: "/"))
        }
        // The push names the piece of work and not the pupil, so the app asks the server whose it is.
        // A push about new work names no piece of work. The page of a guardian needs a child in each case.
        let work = url.queryValue(for: "submission")
        guard work != nil || app == .parent, let request = GetPeopleOfWorkRequest(assignmentURL: url) else {
            return completion(url)
        }
        let assignment = url.removingQueryAndFragment()
        subscription = api.exhaust(request)
            .map { $0.body }
            .replaceError(with: [])
            .map { people in work == nil ? people : people.filter { $0.id.value == work } }
            .receive(on: DispatchQueue.main)
            .sink { [app] people in
                let children = people.reduce(into: [Child]()) { children, person in
                    let page = assignment.appending(components: "submissions", person.user_id.value)
                    guard !children.contains(where: { $0.page == page }) else { return }
                    children.append(Child(name: person.user?.short_name ?? person.user?.name ?? "", page: page))
                }
                if children.count > 1 {
                    choose(children)
                } else {
                    completion(children.first?.page ?? (app == .parent ? nil : assignment))
                }
            }
    }
}

struct APIPersonOfWork: Codable, Equatable {
    struct Person: Codable, Equatable {
        let name: String
        let short_name: String?
    }

    let id: ID
    let user_id: ID
    var user: Person?
}

/// The server gives a guardian only the own children here, and a teacher the pupils of the course.
struct GetPeopleOfWorkRequest: APIRequestable {
    typealias Response = [APIPersonOfWork]

    let path: String
    let query: [APIQueryItem]

    init?(assignmentURL: URL) {
        let parts = assignmentURL.pathComponents
        guard parts.count == 5, parts[1] == "courses", parts[3] == "assignments", parts[4] != "syllabus" else { return nil }
        path = "courses/\(parts[2])/students/submissions"
        query = [
            .perPage(100),
            .include(["user"]),
            .array("student_ids", ["all"]),
            .array("assignment_ids", [parts[4]])
        ]
    }
}
