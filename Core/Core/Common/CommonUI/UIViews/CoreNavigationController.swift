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

open class CoreNavigationController: UINavigationController, VisibilityObservingViewController {
    public var remoteLogger = RemoteLogger.shared
    public override var prefersStatusBarHidden: Bool {
        topViewController?.prefersStatusBarHidden ?? super.prefersStatusBarHidden
    }
    public override var childForStatusBarStyle: UIViewController? {
        if #available(iOS 26, *) {
            topViewController
        } else {
            topViewController?.preferredStatusBarStyle != .default ? topViewController : nil
        }
    }

    public private(set) var visibilityObservation = VisibilityObservation()

    // MARK: - Initializers

    public init() {
        let emptyViewController = EmptyViewController(nibName: nil, bundle: nil)
        super.init(rootViewController: emptyViewController)
        view.backgroundColor = .backgroundLightest
    }

    public override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
        view.backgroundColor = .backgroundLightest
    }

    public override init(rootViewController: UIViewController) {
        super.init(rootViewController: rootViewController)
        view.backgroundColor = .backgroundLightest
    }

    required public init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Lifecycle Methods

    open override func viewDidLoad() {
        super.viewDidLoad()
        self.interactivePopGestureRecognizer?.delegate = self
    }

    open override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Also for pages that do not tell it themselves.
        ActAsUserWindow.fixedBottomBarDidChange()
        updateWaysBack()
        // The window can be narrow or wide by now.
        if let page = topViewController, !(page is UINavigationController), UnsentPages.canHoldAnAnswer(page) {
            UnsentPages.updateBackButton(of: page, in: self)
        }
    }

    open override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        visibilityObservation.viewDidAppear()
    }

    open override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        visibilityObservation.viewDidDisappear()
    }

    // MARK: - Unsent text

    private var asksBeforeSheetCloses = false

    /// Call it also when a page changes what is inside it. Nothing comes on top then, for example at "Next" in a module.
    ///
    /// Each navigation around this one closes this page too. On an iPad, a class lies in one navigation and its right column is another. In a
    /// narrow window, the pages of the left column lie below those of the right one.
    func updateWaysBack() {
        var page: UIViewController? = self
        while let current = page {
            if let navigation = current as? CoreNavigationController {
                navigation.updateSwipes()
                navigation.updateBackMenus()
            }
            page = current.parent
        }
    }

    func updateSwipes() {
        updateSwipeOverThePage()
        updateSwipeDown()
    }

    /// The system also goes back with a swipe in the middle of a page, and that one can not be asked. It is off where a text can stand. The swipe
    /// from the edge stays, and asks.
    private func updateSwipeOverThePage() {
        guard #available(iOS 26, *) else { return }
        interactiveContentPopGestureRecognizer?.isEnabled = topViewController.map(UnsentPages.canHoldAnAnswer) != true
    }

    /// A swipe down closes all pages of a sheet, for example a discussion that was opened from a notice. The system can not wait for the answer
    /// of the web page, so the swipe is locked and only asks.
    private func updateSwipeDown() {
        let mustAsk = parent == nil && presentingViewController != nil && viewControllers.contains(where: UnsentPages.canHoldAnAnswer)
        guard mustAsk != asksBeforeSheetCloses else { return }
        if mustAsk {
            // A sheet that is locked already, or that has a question of its own, stays as it is.
            guard !isModalInPresentation, let sheet = presentationController, sheet.delegate == nil || sheet.delegate === self else { return }
            sheet.delegate = self
        }
        isModalInPresentation = mustAsk
        asksBeforeSheetCloses = mustAsk
    }

    /// The menu lies in the button of the page below. It also leads past a discussion that is itself not on top, for example under a link.
    /// - parameter next: A page that is about to come on top.
    func updateBackMenus(adding next: UIViewController? = nil) {
        let pages = viewControllers + [next].compactMap { $0 }
        // Nobody can go back past the first page, but in a narrow window the pages of the left column lie below it.
        let isInsideAnother = parent is UINavigationController
        let discussion = pages.indices.first { ($0 > 0 || isInsideAnother) && UnsentPages.canHoldAnAnswer(pages[$0]) } ?? pages.count
        for (index, page) in pages.enumerated() {
            let hasPageOnTop = index + 1 < pages.count
            let hasNoMenu = hasPageOnTop && index + 1 >= discussion
            let isOurs = page.navigationItem.backBarButtonItem is BackButtonWithoutMenu
            if hasNoMenu != isOurs { page.navigationItem.backBarButtonItem = hasNoMenu ? BackButtonWithoutMenu.make() : nil }
        }
    }

    /// VoiceOver's gesture for "back".
    open override func accessibilityPerformEscape() -> Bool {
        if viewControllers.count > 1 {
            if goesBackWithAQuestion() { return true }
        } else if asksBeforeSheetCloses {
            UnsentPages.closeSheet(of: self)
            return true
        }
        return super.accessibilityPerformEscape()
    }

    /// The web page can answer only a moment later, so the page does not follow the finger here. It goes back by itself if nothing is written.
    /// - returns: False if there is no discussion on the page, and the swipe can begin.
    func goesBackWithAQuestion() -> Bool {
        guard let page = topViewController, UnsentPages.hasDiscussion(in: page) else { return false }
        UnsentPages.askBeforeLeaving(page) { [weak self, weak page] in
            guard let self, topViewController === page else { return }
            popViewController(animated: true)
        }
        return true
    }

    // MARK: - Navigation Methods

    override public func pushViewController(_ viewController: UIViewController, animated: Bool) {
        // Pushing a navigation controller raises an exception
        // so we prevent that and send an error report to Crashlytics about it.
        if let navController = viewController as? UINavigationController {
            let navControllerName = String(describing: type(of: navController))
            let navStack = navController.viewControllers
                .map { $0.loggableName }
                .joined(separator: ", ")
            remoteLogger.logError(
                name: "Pushing nav controller from CoreNavigationController was prevented",
                reason: "\(navControllerName) [\(navStack)]"
            )
            return
        }

        updateBackMenus(adding: viewController)
        super.pushViewController(viewController, animated: animated)
    }
}

extension CoreNavigationController: UIAdaptivePresentationControllerDelegate {

    public func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        guard asksBeforeSheetCloses else { return }
        UnsentPages.closeSheet(of: self)
    }
}

extension CoreNavigationController: UIGestureRecognizerDelegate {

    /**
     We only want the pop navigation gesture to work when there are multiple view controllers in the stack.
     Enabling it on the root view when it also have a swipe gesture setup causes a weird screen freeze issue.
     */
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard viewControllers.count != 1 else { return false }
        return gestureRecognizer !== interactivePopGestureRecognizer || !goesBackWithAQuestion()
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }
}
