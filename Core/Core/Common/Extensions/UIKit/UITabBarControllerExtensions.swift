//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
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

extension UITabBarController {
    // Call this whenever you really want to get to the root of the specified view controller
    // Will only reset the view controller if it's current selected
    public func resetViewControllerIfSelected(_ viewController: UIViewController) {
        guard selectedViewController == viewController else { return }
        viewController.dismiss(animated: false, completion: nil)
        if let navigationController = viewController as? UINavigationController {
            navigationController.dismiss(animated: false, completion: nil)
            navigationController.popToRootViewController(animated: true)
        } else if let splitViewController = viewController as? UISplitViewController,
                  let masterNav = splitViewController.masterNavigationController {
            masterNav.dismiss(animated: false, completion: nil)
            if (splitViewController.displayMode == .oneBesideSecondary) {
                masterNav.popToRootViewController(animated: true)
            } else {
                // I was unable to get this to animate nicely, there were some weird side effects.
                // Seemed resonable to punt on animations and just make it work
                masterNav.popToRootViewController(animated: false)
                splitViewController.preferredDisplayMode = .oneBesideSecondary
            }
        }
    }

    /// A second tap on a tab closes the pages in it.
    /// - returns: True if a discussion stands there. It is asked first, and the tab must not do anything by itself.
    public func asksBeforeSecondTap(on viewController: UIViewController) -> Bool {
        guard selectedViewController === viewController, UnsentPages.hasDiscussion(in: viewController) else { return false }
        UnsentPages.askBeforeLeaving(viewController) { [weak self] in self?.resetViewControllerIfSelected(viewController) }
        return true
    }

    public func resetSelectedViewController() {
        guard let selected = selectedViewController else { return }
        resetViewControllerIfSelected(selected)
    }

    open override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        selectedViewController?.supportedInterfaceOrientations ?? super.supportedInterfaceOrientations
    }

    // MARK: - Links to a tab

    /// A tab is found by its name and not by its place, because a pupil, a teacher and a parent have different tabs.
    private static let pathsOfTabs = [
        "TabBar.dashboardTab": ["/", "", "/courses", "/groups"],
        "TabBar.coursesTab": ["/", "", "/courses", "/groups"],
        "TabBar.calendarTab": ["/calendar"],
        "TabBar.todoTab": ["/to-do"],
        "TabBar.notificationsTab": ["/notifications"],
        "TabBar.inboxTab": ["/conversations", "/inbox"]
    ]

    /// True if the page is a tab for somebody, but not always for the person who is here.
    public static func isTab(path: String) -> Bool {
        pathsOfTabs.values.contains { $0.contains(path) }
    }

    public func indexOfTab(for path: String) -> Int? {
        viewControllers?.firstIndex { tab in
            tab.tabBarItem.accessibilityIdentifier.flatMap { Self.pathsOfTabs[$0] }?.contains(path) == true
        }
    }
}

extension UIViewController {

    /// Call it on the first page of the window. The tabs of a parent are inside another page.
    public func hasTab(for path: String) -> Bool { tabsInside?.indexOfTab(for: path) != nil }

    /// Closes pages without a question. A link goes through the router, which asks first if something there is not sent.
    /// - returns: False if this person has no tab for the page.
    func openTab(for path: String) -> Bool {
        guard let tabs = tabsInside, let index = tabs.indexOfTab(for: path) else { return false }
        let open = {
            (self as? UINavigationController)?.popToRootViewController(animated: false)
            tabs.selectedIndex = index
            tabs.resetSelectedViewController()
        }
        if presentedViewController == nil {
            open()
        } else {
            dismiss(animated: true) { DispatchQueue.main.async(execute: open) }
        }
        return true
    }

    /// Call it on the first page of the window.
    /// - returns: The pages that close when the tab opens: all in that tab, and those that a parent has over the tabs. Nil if this person has
    ///   no tab for the page.
    func pagesThatClose(whenTabOpensFor path: String) -> [UIViewController]? {
        guard let tabs = tabsInside, let index = tabs.indexOfTab(for: path), let tab = tabs.viewControllers?[index] else { return nil }
        let overTheTabs = (self as? UINavigationController)?.viewControllers.dropFirst() ?? []
        return [tab] + overTheTabs
    }

    private var tabsInside: UITabBarController? {
        self as? UITabBarController ?? children.lazy.compactMap(\.tabsInside).first
    }
}
