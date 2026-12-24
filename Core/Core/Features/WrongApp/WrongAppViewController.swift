//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import SwiftUI

/// Shown to a person who has no class or child here. The upstream app sends them to its other apps in the App Store.
/// This app is the only one of the school, so the person can only log in as somebody else.
public final class WrongAppViewController: UIViewController {

    private weak var delegate: LoginDelegate?

    public static func create(delegate: LoginDelegate?) -> WrongAppViewController {
        let controller = WrongAppViewController()
        controller.delegate = delegate
        return controller
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        navigationController?.setNavigationBarHidden(true, animated: false)
        let content = WrongAppView { [weak self] in
            guard let session = AppEnvironment.shared.currentSession else { return }
            self?.delegate?.userDidLogout(session: session)
        }
        embed(CoreHostingController(content), in: view)
    }
}

private struct WrongAppView: View {
    let logInAgain: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            InteractivePanda(
                scene: ConferencesPanda(),
                title: Text("No Courses", bundle: .core),
                subtitle: Text("It looks like you aren't enrolled in any courses.", bundle: .core)
            )
            Button(action: logInAgain) {
                Text("Log In Again", bundle: .core)
                    .font(.semibold16)
            }
            .identifier("WrongApp.loginButton")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.backgroundLightest)
    }
}
