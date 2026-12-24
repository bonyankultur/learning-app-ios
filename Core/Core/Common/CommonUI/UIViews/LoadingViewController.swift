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

    public static func create() -> UIViewController {
        let controller = loadFromStoryboard()
        return controller
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundLightest

        let isDark = traitCollection.userInterfaceStyle == .dark
        guard let symbol = SchoolLogin.picture(.symbol, isDark: isDark) else { return }
        spinner?.isHidden = true
        let symbolView = UIImageView(image: symbol)
        symbolView.contentMode = .scaleAspectFit
        view.addSubview(symbolView)
        symbolView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            symbolView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            symbolView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            symbolView.widthAnchor.constraint(equalToConstant: 96),
            symbolView.heightAnchor.constraint(equalToConstant: 96)
        ])
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: true)
    }
}
