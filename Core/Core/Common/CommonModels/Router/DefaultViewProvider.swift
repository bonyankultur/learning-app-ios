//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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

/**
 When a split view controller is in split mode it's a common behavior that when a view controller is pushed
 to the master area another view controller also shows up in the split view's detail area.
 View controllers implementing this protocol can provide a default view for such situations.
 */
public protocol DefaultViewProvider: UIViewController {
    var defaultViewRoute: DefaultViewRouteParameters? { get }
    func setDefaultViewRoute(_ route: DefaultViewRouteParameters?)
}

public struct DefaultViewRouteParameters: ExpressibleByStringLiteral {
    let url: String
    let userInfo: [String: Any]?

    public init(url: String, userInfo: [String: Any]? = nil) {
        self.url = url
        self.userInfo = userInfo
    }

    public init(stringLiteral value: StringLiteralType) {
        self.url = value
        self.userInfo = nil
    }
}

extension UIViewController {

    /**
     This method checks if the view controller is a `DefaultViewProvider` with an existing default view.
     If yes and it's in a split view controller in split mode then shows its default view in the split view controller's detail area.
     */
    public func showDefaultDetailViewIfNeeded() {
        guard !isInSplitViewDetail, // a detail view presenting its detail view in the detail view area makes no sense
              isAddedToSplitViewController(), // if we rotate from single column to split view it could happen that the view is not yet added to the split view's detail area
              let defaultViewProvider = self as? DefaultViewProvider,
              let defaultRoute = defaultViewProvider.defaultViewRoute,
              let splitViewController = splitViewController,
              !splitViewController.isCollapsed
        else {
            return
        }

        showBesideUnlessWritten { page in
            AppEnvironment.shared.router.route(
                to: defaultRoute.url,
                userInfo: defaultRoute.userInfo,
                from: page,
                options: .detail
            )
        }
    }

    /// For a page that the app opens beside this one by itself, for example the first entry of a list. The person has not asked for it. So an
    /// answer that is written there stays, and there is no question. That one comes when they open another page, or leave the class.
    /// - parameters:
    ///   - show: Called at once if there is no discussion, and soon after if nothing is written in it.
    func showBesideUnlessWritten(_ show: @escaping (UIViewController) -> Void) {
        guard let detail = splitViewController?.detailNavigationController, UnsentPages.hasDiscussion(in: detail) else { return show(self) }

        let old = detail.topViewController
        UnsentPages.addDiscussions(to: .nothing, in: [detail]) { [weak self, weak detail, weak old] loss in
            // The person can have opened another page by now, on either side, or have made the window narrow.
            guard loss == .nothing, let self, isOnTop, let split = splitViewController, !split.isCollapsed,
                  let detail, split.detailNavigationController === detail, let old, detail.topViewController === old
            else { return }
            show(self)
        }
    }

    private var isOnTop: Bool {
        var page: UIViewController = self
        while let parent = page.parent, !(parent is UINavigationController) { page = parent }
        return page.navigationController?.topViewController === page
    }

    private func isAddedToSplitViewController() -> Bool {
        guard let navController = navigationController,
              let splitController = splitViewController
        else {
            return false
        }

        return splitController.viewControllers.contains(navController)
    }
}
