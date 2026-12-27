//
// This file is part of Canvas.
// Copyright (C) 2017-present  Instructure, Inc.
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

public class EmptyViewController: UIViewController {
    public var navBarStyle: UINavigationBar.Style = .global

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundLightest
    }

    private lazy var hint: UILabel = {
        let label = UILabel()
        label.text = String(localized: "Choose something in the list on the left.", bundle: .core)
        label.font = .scaledNamedFont(.regular16)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .textDark
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        let page = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: page.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -16)
        ])
        return label
    }()
    private var hasHint = false

    public override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        showHint(isInSplitViewDetail && splitViewController?.isCollapsed == false)
    }

    /// Only beside a list. In other places this page stands for a page that is gone, and there is nothing to choose.
    func showHint(_ isBesideList: Bool) {
        guard isBesideList != hasHint else { return }
        hasHint = isBesideList
        hint.isHidden = !isBesideList
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        DispatchQueue.main.asyncAfter(deadline: DispatchTime.now() + 0.1) {
            if let parent = self.navigationController?.parent as? UISplitViewController {
                self.navigationController?.navigationBar.useContextColor(parent.masterNavigationController?.navigationBar.barTintColor)
                return
            }
            self.navigationController?.navigationBar.useStyle(self.navBarStyle)
        }

    }
}
