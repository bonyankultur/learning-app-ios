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

    public enum Reason {
        case noCourses
        /// Only the teachers have a login, and this person is not a teacher of a class yet.
        case noClassYet
    }

    private weak var delegate: LoginDelegate?
    private var reason = Reason.noCourses

    public static func create(delegate: LoginDelegate?, reason: Reason = .noCourses) -> WrongAppViewController {
        let controller = WrongAppViewController()
        controller.delegate = delegate
        controller.reason = reason
        return controller
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        navigationController?.setNavigationBarHidden(true, animated: false)
        let logInAgain: () -> Void = { [weak self] in self?.logInAgain() }
        switch reason {
        case .noCourses: embed(CoreHostingController(WrongAppView(logInAgain: logInAgain)), in: view)
        case .noClassYet: embed(CoreHostingController(NoClassYetView(logInAgain: logInAgain)), in: view)
        }
    }
}

extension WrongAppViewController {

    /// Ends the login, and asks first if something is not sent yet.
    func logInAgain() {
        let env = AppEnvironment.shared
        guard let session = env.sessionOnScreen else { return }
        LogoutQuestion.ask(for: session, env: env, from: self, logout: { [weak self] in
            self?.delegate?.userDidLogout(session: session)
        })
    }
}

private struct WrongAppView: View {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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

private struct NoClassYetView: View {
    let logInAgain: () -> Void
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("No Class Yet", bundle: .core)
                    .font(.semibold20)
                    .foregroundStyle(Color.textDarkest)
                    .accessibilityAddTraits(.isHeader)
                    .identifier("NoClassYet.title")
                Text("You are not added to any class in the app. Contact the school.", bundle: .core)
                    .font(.regular16)
                    .foregroundStyle(Color.textDarkest)
            }
            .multilineTextAlignment(.center)
            Button(action: logInAgain) {
                Text("Log In Again", bundle: .core)
                    .font(.bold16)
                    .foregroundStyle(Color(Brand.shared.buttonPrimaryText))
                    .padding(.horizontal, 40)
                    .frame(minHeight: 50)
                    .background(Color(Brand.shared.buttonPrimaryBackground), in: Capsule())
            }
            .buttonStyle(.plain)
            .identifier("NoClassYet.loginButton")
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.backgroundLightest)
    }
}
