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
 This custom navigation controllers wraps the pushed viewcontroller into a split view controller and pushes
 this instead of the original view controller. The purpose of why this needed is to work around a UIKit limitation
 that throws an error when we try to directly push a split view controller into a navigation controller. This subclass
 also synchronizes its navigation bar and the split view's navigation bar so only one is visible at a time.
 */
public class DashboardContainerViewController: CoreNavigationController {
    public typealias SplitViewController = UISplitViewController & UINavigationControllerDelegate
    private let splitViewControllerFactory: () -> SplitViewController
    /// A class, or another page in two columns. True also during a swipe back, because the person can still stop it.
    private(set) var isPageOpen = false

    public init(rootViewController: UIViewController,
                splitViewControllerFactory: @escaping () -> SplitViewController) {
        self.splitViewControllerFactory = splitViewControllerFactory
        super.init(rootViewController: rootViewController)
        self.delegate = self
    }

    required public init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func show(_ vc: UIViewController, sender: Any?) {
        vc.addNavigationButton(
            .back { [weak self] in
                guard let self, !goesBackWithAQuestion() else { return }
                popViewController(animated: true)
            },
            side: .left
        )

        let split = makeSplitViewController(masterViewController: vc)
        let container = UIViewController()
        container.navigationItem.hidesBackButton = true
        container.embed(split, in: container.view)

        super.show(container, sender: sender)
    }

    public override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        pageDidChange(to: topViewController, animated: false)
    }

    // MARK: - Tabs

    private func pageDidChange(to page: UIViewController?, animated: Bool) {
        isPageOpen = page != nil && page !== viewControllers.first
        (tabBarController as? CoreTabBarController)?.updateTabs(animated: animated)
    }

    private func pageWillChange(to page: UIViewController, animated: Bool) {
        guard animated, let transitionCoordinator else { return pageDidChange(to: page, animated: false) }

        if transitionCoordinator.isInteractive {
            // The tabs come when the finger lets the page go, and not when it only pulls at it.
            transitionCoordinator.notifyWhenInteractionChanges { [weak self] in
                if !$0.isCancelled { self?.pageDidChange(to: page, animated: true) }
            }
        } else {
            pageDidChange(to: page, animated: true)
        }
        // Also a movement that began with the arrow can be caught and stopped.
        transitionCoordinator.animate(alongsideTransition: nil) { [weak self] in
            if $0.isCancelled { self?.pageDidChange(to: $0.viewController(forKey: .from), animated: false) }
        }
    }

    // MARK: - UIGestureRecognizerDelegate

    /**
     The purpose of this override is to prevent the swipe-to-pop gesture recognizer working in case there are view controllers inside
     the split view controller's master area. In this case the split's navigation controller will handle the gesture and pop its view controller.
     When the nav controller in the split view ran out of view controllers we activate our gesture recogniser so the whole split view can be dismissed.
     */
    public override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer == interactivePopGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }

        guard viewControllers.count > 1,
              let split = viewControllers.last?.children.first as? UISplitViewController,
              let masterNav = split.masterNavigationController
        else {
            return false
        }

        return masterNav.viewControllers.count == 1 && !goesBackWithAQuestion()
    }

    // MARK: - Private Methods

    private func makeSplitViewController(masterViewController: UIViewController) -> UIViewController {
        let split = splitViewControllerFactory()
        split.preferredDisplayMode = .oneBesideSecondary
        split.viewControllers = [
            CoreNavigationController(rootViewController: masterViewController),
            CoreNavigationController(rootViewController: EmptyViewController())
        ]
        split.masterNavigationController?.delegate = split
        return split
    }
}

extension DashboardContainerViewController: UINavigationControllerDelegate {

    /**
     We are pushing a split view controller that has its own navigation controllers so to avoid having two navigation bars
     displaying on top of each other we hide the outer navigation bar so the split view can display as a full screen controller.
     */
     public func navigationController(_ navigationController: UINavigationController,
                                      willShow viewController: UIViewController, animated: Bool) {
         let isPush = navigationController.viewControllers.count > 1
         // re-showing the navigation bar with no animation on regular
         // horizontal size class (full iPad size), as it could
         // break the navigation bar when swiping back to dashboard
         let isCompact = traitCollection.horizontalSizeClass == .compact
         let canBeAnimated = isCompact
         setNavigationBarHidden(isPush, animated: canBeAnimated && animated)
         pageWillChange(to: viewController, animated: animated)
    }

    public func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        pageDidChange(to: viewController, animated: false)
    }
}
