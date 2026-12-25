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
        /// The phone is offline. The report stays on it and goes later by itself.
        case waits
        case failed
    }

    /// Collects the facts at once, so that the requests of the fault are still among the last ones.
    /// - parameters:
    ///   - page: The page under the test menu.
    public init(page: UIViewController?, env: AppEnvironment = .shared) {
        let session = env.currentSession
        let context = env.database.viewContext
        let profile: UserProfile? = session.flatMap { context.first(where: #keyPath(UserProfile.id), equals: $0.userID) }
        let route = page?.pagesOnScreen.compactMap { $0.openedAddress }.last.map { FaultLog.route($0.path) } ?? FaultLog.shared.lastRoute

        loginName = profile?.loginID ?? session.map { "user \($0.userID)" }
        facts = [
            "Time: \(Date().ISO8601Format(.init(timeZone: .current)))",
            "App: \(Bundle.main.fact("CFBundleShortVersionString")) (\(Bundle.main.fact("CFBundleVersion"))), iOS \(UIDevice.current.systemVersion)",
            "Person: \(loginName ?? "nobody"), \(env.app?.rawValue ?? "no role")\(session?.isChildView == true ? ", opened by a parent" : "")",
            "Page: \(route ?? "not known")\(Self.numbers(of: route, in: context))"
        ]
        requests = FaultLog.shared.requests
        pages = FaultLog.shared.pages
    }

    public func send() -> Outcome {
        let isOffline = OfflineModeAssembly.make().isNetworkOffline()
        guard FaultReportSender.send(self) else { return .failed }
        return isOffline ? .waits : .sent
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

private extension Bundle {

    func fact(_ key: String) -> String {
        object(forInfoDictionaryKey: key) as? String ?? "-"
    }
}

#endif
