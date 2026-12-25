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

import UIKit

private var openedAddressKey: UInt8 = 0

extension UIViewController {

    /// The address that opened this page. So the app can tell if the page of a notice is already on the screen.
    public var openedAddress: URL? {
        get { objc_getAssociatedObject(self, &openedAddressKey) as? URL }
        set { objc_setAssociatedObject(self, &openedAddressKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    /// The router calls this for each page that it makes. If one route hands over to another, the last one knows it best.
    func rememberOpenedAddress(_ url: URLComponents) {
        // A navigation controller stays while its pages change.
        let page = (self as? UINavigationController)?.viewControllers.first ?? self
        #if TEST_MENU
        FaultLog.shared.addPage(url.path)
        #endif
        if page.openedAddress == nil {
            page.openedAddress = url.url
        }
    }
}

/// Different addresses can open the same page. This is one form for all of them.
struct PageAddress {
    let parts: [String]

    init(_ url: URL, app: AppEnvironment.App?) {
        let url = URLComponents.parse(url)
        var parts = url.path.split(separator: "/").map { String($0) }
        if parts.count == 4, ["announcements", "discussions"].contains(parts[2]) {
            parts[2] = "discussion_topics"
        }
        // From these places the student's routes open the task, and not the page of the handed-in work.
        let opensTask = url.originIsNotification || url.originIsCalendar || url.originIsTodo
        if app == .student, opensTask, parts.count == 6, parts[2] == "assignments", parts[4] == "submissions" {
            parts.removeLast(2)
        }
        self.parts = parts
    }
}

extension PushNotice {

    /// Whether a page shows the news of this notice, and not only the way to it. If it is not sure, the answer is no.
    /// - parameters:
    ///   - url: The address in the notice.
    ///   - page: The address that opened the page.
    func isShown(at page: URL, url: URL, app: AppEnvironment.App?) -> Bool {
        let shown = PageAddress(page, app: app).parts
        let named = PageAddress(url, app: app).parts
        switch (self, app) {
        case (.message, _), (.classNews, _), (.task, .student):
            return shown == named
        case (.task, .parent):
            // The page of a parent can name the child too.
            return shown.starts(with: named)
        case (.result, .student):
            return shown == Array(named.prefix(4))
        case (.comment, .student):
            // The page of the task has no comments. The page of the handed-in work has them.
            return shown.starts(with: Array(named.prefix(4)) + ["submissions"])
        default:
            // For example a result of a child: the parent's page says only that there is one.
            return false
        }
    }
}
