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

#if TEST_MENU

import CoreData
import UIKit

extension FaultReport {

    public enum Outcome {
        case sent
        /// Canvas did not answer. The report stays on the phone and goes later by itself, with the login of the same person.
        case waits
        case failed
    }

    /// Collects the facts at once, so that the requests of the fault are still among the last ones.
    /// - parameters:
    ///   - page: The page under the test menu.
    public init(page: UIViewController?, env: AppEnvironment = .shared) {
        let session = env.currentSession
        let context = env.database.viewContext
        let place = Self.place(of: page) ?? FaultLog.shared.lastRoute.map {
            (route: $0, text: FaultLog.text(route: $0, tabName: FaultLog.shared.tabName(route: $0)))
        }

        // Canvas also has a login name, but for a school with its own login server that is only a long number.
        personName = session?.userName
        facts = [
            "Time: \(Date().ISO8601Format(.init(timeZone: .current)))",
            "App: \(Bundle.main.fact("CFBundleShortVersionString")) (\(Bundle.main.fact("CFBundleVersion"))), iOS \(UIDevice.current.systemVersion)",
            "Person: \(personName ?? "nobody"), " + (session?.isChildView == true
                ? "opened by \(session?.original()?.userName ?? "a parent")"
                : env.app?.rawValue ?? "no role"),
            "Page: \(place?.text ?? "not known")\(Self.numbers(of: place?.route, in: context))"
        ]
        requests = FaultLog.shared.requests
        pages = FaultLog.shared.pages
    }

    /// Reports that could not be sent before. Call it when a person has logged in.
    public static func sendWaiting(env: AppEnvironment) {
        FaultReportSender.shared.start(env: env)
    }

    /// - parameters:
    ///   - completion: Is called once. `sent` only if Canvas has the files. A slow network does not hold the page longer than 20
    ///     seconds, and the report goes on.
    public func send(env: AppEnvironment, completion: @escaping (Outcome) -> Void) {
        var waiting: ((Outcome) -> Void)? = completion
        let finish = { (outcome: Outcome) in
            waiting?(outcome)
            waiting = nil
        }
        FaultReportSender.shared.send(self, env: env, completion: finish)
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { finish(.waits) }
    }

    /// The innermost page that knows its address. The first page of a tab has none, so there the tab gives it.
    private static func place(of page: UIViewController?) -> (route: String, text: String)? {
        let pages = page?.pagesOnScreen ?? []
        if pages.contains(where: { $0.openedAddress?.path == FaultLog.sideMenu }) {
            return place(of: page?.presentingViewController)
        }
        return pages.compactMap { page -> (route: String, text: String)? in
            if let address = page.openedAddress {
                let route = FaultLog.pageRoute(address.path)
                return (route: route, text: route)
            }
            return page.faultLogTab.map { (route: $0.route, text: FaultLog.text(route: $0.route, tabName: $0.name)) }
        }.last
    }

    /// The numbers of the course and of its class. The names are not necessary to find them.
    private static func numbers(of route: String?, in context: NSManagedObjectContext) -> String {
        guard let parts = route?.split(separator: "/"), parts.count > 1, parts[0] == "courses" else { return "" }
        let courseID = String(parts[1])
        let cards: [DashboardCard] = context.fetch()
        var homeroomID = cards.homerooms.first { homeroom in
            homeroom.id == courseID || cards.courses(inHomeroom: homeroom).contains { $0.id == courseID }
        }?.id
        if homeroomID == nil {
            // A parent has no cards.
            let courses: [Course] = context.fetch()
            homeroomID = courses.first { $0.id == courseID }?.homeroom(in: courses)?.id
        }
        return ", kurs \(courseID), class \(homeroomID ?? "not known")"
    }
}

extension UIViewController {

    /// The app's own address and the name on the bar, if this page is a tab of a pupil, a teacher or a parent.
    var faultLogTab: (route: String, name: String?)? {
        let routes = [
            "TabBar.dashboardTab": "/",
            "TabBar.coursesTab": "/",
            "TabBar.calendarTab": "/calendar",
            "TabBar.todoTab": "/to-do",
            "TabBar.notificationsTab": "/notifications",
            "TabBar.alertsTab": "/alerts",
            "TabBar.inboxTab": "/conversations"
        ]
        return tabBarItem.accessibilityIdentifier
            .flatMap { routes[$0] }
            .map { (route: $0, name: tabBarItem.title) }
    }
}

private extension Bundle {

    func fact(_ key: String) -> String {
        object(forInfoDictionaryKey: key) as? String ?? "-"
    }
}

#endif
