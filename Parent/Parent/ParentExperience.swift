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

import Core
import UIKit
import UserNotifications

var currentStudentID: String?

/// The parent's view as a building block, so that one app can open it after the login.
public enum ParentExperience {

    public static var appRouter: Router { router }

    public static func makeRootViewController(env: AppEnvironment) -> UIViewController {
        currentStudentID = env.userDefaults?.parentCurrentStudentID
        if currentStudentID == nil {
            // The colours of the children start again from the first one, as in the separate parent app.
            ColorScheme.clear()
        }
        return ParentContainerNavigationController(rootViewController: DashboardViewController.create())
    }
    // MARK: - Reminders

    /// Opens the page of a reminder, for the child that it was set for.
    public static func openReminder(_ userInfo: [AnyHashable: Any], env: AppEnvironment, from controller: UIViewController) {
        guard let url = userInfo[RemindableActionURLKey] as? String,
              let studentID = userInfo[RemindableStudentIDKey] as? String
        else { return }

        // It must not open for another person. When its parent leaves, it goes away, see `removeReminders`.
        if let account = userInfo[RemindableAccountKey] as? String, account != env.currentSession?.uniqueID { return }

        // The routes read the child from here. The pages below this one still belong to the child that the parent chose.
        let chosenStudentID = currentStudentID
        currentStudentID = studentID
        env.router.route(to: url, from: controller, options: .modal(embedInNav: true, addDoneButton: true))
        currentStudentID = chosenStudentID
    }

    /// Takes the reminders of a parent off the phone when this person logs out or another account opens, because they name the
    /// child's work. A reminder from an older version does not say who set it, so it goes away too.
    /// - parameters:
    ///   - session: The account that was open. In a child's view it is the parent who leaves.
    ///   - next: The account that opens now, or nil for the start page. A parent who comes back from a child's view does not leave.
    public static func removeReminders(
        of session: LoginSession?,
        whenChangingTo next: LoginSession? = nil,
        notificationCenter: UserNotificationCenterProtocol = UNUserNotificationCenter.current()
    ) {
        guard let session else { return }
        let person = session.isChildView ? session.original() ?? session : session
        guard person != next else { return }

        let account = person.uniqueID
        let identifiers: @Sendable ([UNNotificationRequest]) -> [String] = { requests in
            requests.filter { request in
                let userInfo = request.content.userInfo
                guard userInfo[RemindableStudentIDKey] != nil else { return false }
                let owner = userInfo[RemindableAccountKey] as? String ?? ""
                return owner.isEmpty || owner == account
            }
            .map(\.identifier)
        }
        notificationCenter.getPendingNotificationRequests { requests in
            notificationCenter.removePendingNotificationRequests(withIdentifiers: identifiers(requests))
        }
        notificationCenter.getDeliveredNotificationRequests { requests in
            notificationCenter.removeDeliveredNotifications(withIdentifiers: identifiers(requests))
        }
    }

    // MARK: - Web pages

    /// Asks if the school limits the web pages of a parent. Without an answer, the last one counts.
    public static func loadWebLimit(env: AppEnvironment) {
        guard var defaults = env.userDefaults else { return }
        env.api.makeRequest(GetUserRequest(userID: "self")) { user, _, _ in
            guard let user else { return }
            defaults.limitWebAccess = user.permissions?.limit_parent_app_web_access
        }
    }

    /// Opens a web page inside the app if the school limits the web pages of a parent. The parent can read it, but not go on from there.
    /// - returns: False if there is no limit. The caller then opens the page in the browser.
    public static func openLimitedWebPage(_ url: URL, env: AppEnvironment, from controller: UIViewController) -> Bool {
        guard env.userDefaults?.limitWebAccess == true, url.scheme?.hasPrefix("http") == true else { return false }
        let page = CoreWebViewController(features: [.invertColorsInDarkMode])
        page.isInteractionLimited = true
        page.webView.load(URLRequest(url: url))
        env.router.show(page, from: controller, options: .modal(.fullScreen, embedInNav: true, addDoneButton: true))
        return true
    }
}
