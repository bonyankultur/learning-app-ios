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

import AVKit
import UIKit
import WebKit

public protocol ViewControllerLoader {}
extension UIViewController: ViewControllerLoader {}
extension ViewControllerLoader where Self: UIViewController {
    /// Instantiates and returns the view controller.
    /// This can assume that the identifier matches the type name.
    public static func loadFromStoryboard(withIdentifier identifier: String = String(describing: Self.self), bundle: Bundle? = nil) -> Self {
        let storyboard = UIStoryboard(name: identifier, bundle: bundle ?? Bundle(for: self))
        guard let viewController = storyboard.instantiateViewController(withIdentifier: identifier) as? Self else {
            fatalError("Could not create \(identifier) from a storyboard.")
        }
        return viewController
    }

    /// Returns a newly initialized view controller.
    /// This can assume the nib name matches the type name and the bundle contains the type.
    public static func loadFromXib(nibName name: String = String(describing: Self.self)) -> Self {
        return Self.init(nibName: name, bundle: Bundle(for: self))
    }
}

extension UIViewController {
    public enum NavigationItemSide {
        case right
        case left
    }

    public var isInSplitViewDetail: Bool {
        if
            let splitView = splitViewController,
            splitView.viewControllers.count == 2,
            let nav = splitView.viewControllers.last as? UINavigationController,
            nav.viewControllers.contains(self) || (parent != nil && nav.viewControllers.contains(parent!)) {
            return true
        }
        return false
    }

    @available(iOS, deprecated: 26)
    public var splitDisplayModeButtonItem: UIBarButtonItem? {
        guard let splitView = splitViewController else { return nil }
        let defaultButton = splitView.displayModeButtonItem
        let isExpanded = splitView.displayMode == .oneOverSecondary || splitView.displayMode == .secondaryOnly
        let icon: UIImage = isExpanded ? .exitFullScreenLine : .fullScreenLine
        let buttonItem = UIBarButtonItem(image: icon, style: .plain, target: defaultButton.target, action: defaultButton.action)
        buttonItem.accessibilityLabel = splitView.isCollapsed ? String(localized: "Collapse", bundle: .core) : String(localized: "Expand", bundle: .core)
        return buttonItem
    }

    public func findParentViewController<T: UIViewController>() -> T? {
        if let self = self as? T {
            return self
        } else if let parent {
            return parent.findParentViewController()
        } else {
            return nil
        }
    }

    public func findAllChildViewControllers<T: UIViewController>(ofType type: T.Type) -> Set<T> {
        var result = Set<T>()

        for subview in children {
            if let match = subview as? T {
                result.insert(match)
            }
            result.formUnion(subview.findAllChildViewControllers(ofType: type))
        }

        return result
    }

    public func addNavigationButton(_ button: UIBarButtonItem, side: NavigationItemSide) {
        switch side {
        case .right:
            navigationItem.rightBarButtonItems = [button] + (navigationItem.rightBarButtonItems ?? [])
        case .left:
            navigationItem.leftBarButtonItems = [button] + (navigationItem.leftBarButtonItems ?? [])
        }
    }

    public func addCancelButton(side: NavigationItemSide = .right) {
        addDismissBarButton(.cancel, side: side)
    }

    public func addDoneButton(side: NavigationItemSide = .right) {
        addDismissBarButton(.done, side: side)
    }

    /// - parameter barButtonSystemItem: `.cancel` for a page whose work goes away with this button. With "Done", a person would believe that it is
    ///   sent. Each other value is "Done".
    public func addDismissBarButton(_ barButtonSystemItem: UIBarButtonItem.SystemItem, side: NavigationItemSide) {
        let isCancel = barButtonSystemItem == .cancel
        let title = isCancel ? String(localized: "Cancel", bundle: .core) : String(localized: "Done", bundle: .core)
        let button = {
            if #available(iOS 26, *) {
                UIBarButtonItem(title: title, style: isCancel ? .plain : .prominent, target: self, action: #selector(dismissDoneButton))
            } else {
                UIBarButtonItem(barButtonSystemItem: barButtonSystemItem, target: self, action: #selector(dismissDoneButton))
            }
        }()
        // As in the bars with the modal style. Not every page sets that one, and the button would then have the blue of the system.
        button.tintColor = Brand.shared.linkColor
        button.accessibilityIdentifier = "screen.dismiss"
        addNavigationButton(button, side: side)
    }

    @objc func dismissDoneButton() {
        // An answer in a discussion would go away with the page.
        UnsentPages.closeSheet(of: self)
    }

    public func topMostViewController() -> UIViewController? {
        if let presented = presentedViewController {
            return presented.topMostViewController()
        } else if let tabBarSelected = (self as? UITabBarController)?.selectedViewController {
            return tabBarSelected.topMostViewController()
        } else if let columns = (self as? TabWithColumns)?.columns {
            // A new page belongs into a column, and not over both.
            return columns.topMostViewController()
        } else if let navVisible = (self as? UINavigationController)?.visibleViewController {
            return navVisible.topMostViewController()
        } else {
            return self
        }
    }

    /// This page and the pages inside it that a person can see now.
    var pagesOnScreen: [UIViewController] {
        let inside: [UIViewController?]
        switch self {
        case let tabs as UITabBarController: inside = [tabs.selectedViewController]
        case let navigation as UINavigationController: inside = [navigation.topViewController]
        // The page before this one stays loaded beside it.
        case let pages as PagesViewController: inside = [pages.currentPage]
        default: inside = children
        }
        return [self] + inside
            .compactMap { $0 }
            .filter { $0.viewIfLoaded?.window != nil }
            .flatMap { $0.pagesOnScreen }
    }

    public func unembed() {
        willMove(toParent: nil)
        removeFromParent()
        view.removeFromSuperview()
        didMove(toParent: nil)
    }

    public func embed(_ child: UIViewController, in container: UIView, constraintHandler: ((UIViewController, UIView) -> Void)? = nil) {
        addChild(child)
        container.addSubview(child.view)
        if let constraintHandler = constraintHandler {
            constraintHandler(child, container)
        } else {
            child.view.pin(inside: container)
        }
        child.didMove(toParent: self)
    }

    func syncNavigationBar(with viewController: UIViewController) -> [NSKeyValueObservation] {
        title = viewController.title
        // Some pages set only the title of their bar.
        navigationItem.title = viewController.navigationItem.title ?? viewController.title
        navigationItem.titleView = viewController.navigationItem.titleView
        syncSubtitle(with: viewController)
        let right = navigationItem.rightBarButtonItems ?? []
        let left = navigationItem.leftBarButtonItems ?? []
        let leftItemsSupplementBackButton = navigationItem.leftItemsSupplementBackButton
        navigationItem.rightBarButtonItems = (right + (viewController.navigationItem.rightBarButtonItems ?? [])).removeDuplicates()
        navigationItem.leftBarButtonItems = (viewController.navigationItem.leftBarButtonItems ?? []) + left
        navigationItem.leftItemsSupplementBackButton = viewController.navigationItem.leftItemsSupplementBackButton || leftItemsSupplementBackButton

        var observations = [
            viewController.observe(\.title) { [weak self] item, _ in
                self?.title = item.title
            },
            viewController.navigationItem.observe(\.title) { [weak self, weak viewController] item, _ in
                self?.navigationItem.title = item.title
                viewController.map { self?.syncSubtitle(with: $0) }
            },
            viewController.navigationItem.observe(\.titleView) { [weak self, weak viewController] item, _ in
                self?.navigationItem.titleView = item.titleView
                viewController.map { self?.syncSubtitle(with: $0) }
            },
            viewController.navigationItem.observe(\.rightBarButtonItems) { [weak self] item, _ in
                self?.navigationItem.rightBarButtonItems = ((item.rightBarButtonItems ?? []) + right).removeDuplicates()
            },
            viewController.navigationItem.observe(\.leftBarButtonItems) { [weak self] item, _ in
                self?.navigationItem.leftBarButtonItems = ((item.leftBarButtonItems ?? []) + left).removeDuplicates()
            },
            viewController.navigationItem.observe(\.leftItemsSupplementBackButton) { [weak self] item, _ in
                self?.navigationItem.leftItemsSupplementBackButton = item.leftItemsSupplementBackButton || leftItemsSupplementBackButton
            },
            viewController.navigationItem.observe(\.trailingItemGroups) { [weak self] item, _ in
                let groupButtons = item.trailingItemGroups.flatMap { itemGroup in
                    itemGroup.barButtonItems
                }
                self?.navigationItem.rightBarButtonItems = groupButtons + right
            }
        ]
        if #available(iOS 26, *) {
            observations.append(viewController.navigationItem.observe(\.subtitle) { [weak self, weak viewController] _, _ in
                viewController.map { self?.syncSubtitle(with: $0) }
            })
        }

        return observations
    }

    /// The line with the course under the title. A title view has its own second line. An inner page without such a line, for
    /// example an offline film, must not take away the line of the page around it.
    private func syncSubtitle(with viewController: UIViewController) {
        guard #available(iOS 26, *) else { return }
        let item = viewController.navigationItem
        if item.titleView != nil {
            navigationItem.subtitle = nil
        } else if let subtitle = item.subtitle {
            navigationItem.subtitle = subtitle
        }
    }

    public func showNotificationsPermissionError() {
        let env = AppEnvironment.shared

        let alert = UIAlertController(
            title: String(localized: "Permission Needed", bundle: .core),
            message: String(localized: "You must allow notifications in Settings to set reminders.", bundle: .core),
            preferredStyle: .alert
        )

        alert.addAction(
            AlertAction(String(localized: "Settings", bundle: .core), style: .default) { _ in
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                AppEnvironment.shared.loginDelegate?.openExternalURL(url)
            }
        )

        alert.addAction(
            AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel)
        )

        env.router.show(alert, from: self, options: .modal())
    }

    /// Pauses media playback on all `WKWebView` instances in the view hierarchy.
    @objc
    public func pauseWebViewPlayback() {
        view.findAllSubviews(ofType: WKWebView.self).forEach { $0.pauseAllMediaPlayback() }
    }

    /// Pauses media playback on all `AVPlayerViewController` instances in the view hierarchy.
    @objc
    public func pauseMediaPlayback() {
        findAllChildViewControllers(ofType: AVPlayerViewController.self).forEach { $0.player?.pause() }
    }

#if DEBUG

    public func printViewControllerHierarchy(nestingLevel: Int = 0) {
        let prefix = (nestingLevel == 0) ? "" : String(repeating: " ", count: nestingLevel * 4).appending("|-")
        print("\(prefix)\(type(of: self))")

        for childViewController in children {
            childViewController.printViewControllerHierarchy(nestingLevel: nestingLevel + 1)
        }
    }

#endif
}

public class ResetTransitionDelegate: NSObject, UIViewControllerTransitioningDelegate {
    public static let shared = ResetTransitionDelegate()
}
