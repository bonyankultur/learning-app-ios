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

/// The page between the login and the first page: the school's symbol, still. A school without a symbol gets a spinner.
public class LoadingViewController: UIViewController {
    @IBOutlet weak var spinner: CircleProgressView?
    private let symbolView = UIImageView()
    private lazy var symbolSide = symbolView.widthAnchor.constraint(equalToConstant: 0)

    public static func create() -> UIViewController {
        let controller = loadFromStoryboard()
        return controller
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundLightest

        symbolView.contentMode = .scaleAspectFit
        view.addSubview(symbolView)
        symbolView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            symbolView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            symbolView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            symbolSide,
            symbolView.heightAnchor.constraint(equalTo: symbolView.widthAnchor)
        ])
        showSymbol()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (controller: LoadingViewController, _) in
            controller.showSymbol()
        }
    }

    /// The person can choose light or dark in the app, and the page knows that only when it is in its window.
    public override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        showSymbol()
    }

    /// Before the layout, so that the symbol never stands there in another size.
    public override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        symbolSide.constant = Self.symbolSide(in: (view.window ?? view).bounds.size)
    }

    /// The same after a turn, because only the short side counts.
    static func symbolSide(in window: CGSize) -> CGFloat {
        min(min(window.width, window.height) / 3, 200).rounded()
    }

    private func showSymbol() {
        symbolView.image = SchoolLogin.picture(.symbol, isDark: traitCollection.userInterfaceStyle == .dark)
        spinner?.isHidden = symbolView.image != nil
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: true)
    }
}
