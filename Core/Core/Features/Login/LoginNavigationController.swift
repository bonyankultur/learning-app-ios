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

public class LoginNavigationController: UINavigationController, UINavigationControllerDelegate {
    weak var loginDelegate: LoginDelegate?
    var app: App = .student

    public static func create(loginDelegate: LoginDelegate, fromLaunch: Bool = false, app: App) -> LoginNavigationController {
        // It counts as "no network" until the first answer about the network comes, so it must not start only at the first tap.
        OfflineModeAssembly.make()
        weak var navigation: LoginNavigationController?
        let startView = SchoolStartView(
            school: .current,
            viewModel: SchoolStartViewModel(loginDelegate: loginDelegate),
            logIn: { navigation?.logIn() }
        )
        let controller = LoginNavigationController(rootViewController: CoreHostingController(startView))
        navigation = controller
        controller.app = app
        controller.loginDelegate = loginDelegate
        return controller
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        if #unavailable(iOS 26) {
            navigationBar.useStyle(.global)
        }
        isNavigationBarHidden = true
        delegate = self
    }

    /// A change of the person opens this page while the last person is still logged in.
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        SchoolTelemetry.stopPictures(.startPage)
    }

    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        SchoolTelemetry.allowPictures(.startPage)
    }

    /// The start page has no bar, also when the person comes back from the login page.
    public func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        setNavigationBarHidden(viewController === viewControllers.first, animated: animated)
    }

    /// The web page takes its server from `SchoolLogin`, so it cannot open another one.
    public func logIn() {
        if OfflineModeAssembly.make().isNetworkOffline() {
            return UIAlertController.showItemNotAvailableInOfflineAlert()
        }
        pushViewController(LoginWebViewController.create(loginDelegate: loginDelegate, method: .normalLogin), animated: true)
    }
}

public extension UIWindow {

    var isShowingLoginStartViewController: Bool {
        (rootViewController as? LoginNavigationController)?.viewControllers.count == 1
    }
}
