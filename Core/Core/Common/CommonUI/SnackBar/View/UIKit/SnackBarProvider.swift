//
// This file is part of Canvas.
// Copyright (C) 2024-present  Instructure, Inc.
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

public protocol SnackBarProvider {
    var snackBarViewModel: SnackBarViewModel { get }
}

public extension WeakViewController {

    func findSnackBarViewModel() -> SnackBarViewModel? {
        value.findSnackBarViewModel()
    }
}

public extension UIViewController {

    func findSnackBarViewModel() -> SnackBarViewModel? {
        if let provider = self as? SnackBarProvider {
            return provider.snackBarViewModel
        }

        if let parent {
            return parent.findSnackBarViewModel()
        } else if let presentingViewController {
            return presentingViewController.findSnackBarViewModel()
        }

        return nil
    }
}

public extension SnackBarProvider where Self: UIViewController {

    func addSnackBar() {
        addSnackBar(viewModel: snackBarViewModel)
    }
}

private var addedSnackBarKey: UInt8 = 0

extension UIViewController {

    /// For a line that must be on the page that the person sees. `findSnackBarViewModel()` also finds a bar that lies under a sheet, where
    /// nobody sees the line. A sheet without a bar of its own gets one here.
    public func snackBarOnScreen() -> SnackBarViewModel {
        if let provider = self as? SnackBarProvider { return provider.snackBarViewModel }
        if let parent { return parent.snackBarOnScreen() }
        if let added = objc_getAssociatedObject(self, &addedSnackBarKey) as? SnackBarViewModel { return added }

        let viewModel = SnackBarViewModel()
        objc_setAssociatedObject(self, &addedSnackBarKey, viewModel, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        addSnackBar(viewModel: viewModel)
        return viewModel
    }

    fileprivate func addSnackBar(viewModel: SnackBarViewModel) {
        let snackView = SnackBarViewController(viewModel: viewModel).view!
        view.addSubview(snackView)
        snackView.pin(inside: view, bottom: nil)
        let bottom = snackView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        bottom.isActive = true

        // The tabs come and go with the pages, and in a parent's app they belong to a page inside this one.
        viewModel.willShowSnack = { [weak self, weak snackView, weak bottom] in
            guard let self, let snackView else { return }
            view.bringSubviewToFront(snackView)
            bottom?.constant = -heightOfTabBar
            view.layoutIfNeeded()
        }
    }

    /// From the lower edge of this page to the top of the tabs. An iPad can have them at the top, and then nothing is in the way.
    private var heightOfTabBar: CGFloat {
        let tops = pagesOnScreen
            .compactMap { ($0 as? UITabBarController)?.tabBar }
            .filter { $0.window != nil && !$0.isHidden && $0.alpha > 0 }
            .map { $0.convert($0.bounds, to: view).minY }
            .filter { $0 > view.bounds.midY }
        return tops.min().map { max(0, view.bounds.maxY - $0) } ?? 0
    }
}
