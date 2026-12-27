//
// This file is part of Canvas.
// Copyright (C) 2021-present  Instructure, Inc.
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

struct SideMenuBottomSection: View {
    @Environment(\.appEnvironment) var env
    @Environment(\.viewController) var controller
    @Environment(\.openURL) private var openURL

    @ObservedObject var helpLinks: Store<GetAccountHelpLinks>
    @ObservedObject var permissions: Store<GetContextPermissions>

    @StateObject private var offlineModeViewModel = OfflineModeViewModel(interactor: OfflineModeAssembly.make())

    var dashboard: UIViewController {
        guard var dashboard = controller.value.presentingViewController else {
            return UIViewController()
        }
        if let tabs = dashboard as? UITabBarController {
            dashboard = tabs.selectedViewController ?? tabs
        }
        if let split = dashboard as? UISplitViewController {
            dashboard = split.masterNavigationController ?? split
        }
        return dashboard
    }

    #if DEBUG
    @State var showDevMenu = true
    #else
    @State var showDevMenu = Self.readDevMenuVisibilityFromUserDefaults()
    #endif

    var canActAsUser: Bool {
        if env.currentSession?.baseURL.host?.hasPrefix("siteadmin.") == true {
            return true
        } else {
            return permissions.first?.becomeUser ?? false
        }
    }

    init(_ enrollment: HelpLinkEnrollment) {
        let env = AppEnvironment.shared
        helpLinks = env.subscribe(GetAccountHelpLinks(for: enrollment))
        permissions = env.subscribe(GetContextPermissions(context: .account("self"), permissions: [.becomeUser]))
    }

    /// The first one is only the title. One of the others can lead to a new message.
    var shownHelpLinks: [HelpLink] {
        helpLinks.dropFirst().filter { link in
            link.route.map { env.sessionOnScreen?.canOpenPage(at: $0.path) != false } ?? true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if showDevMenu {
                SideMenuDeveloperOptionsSection(onDeveloperMenuTap: {
                    route(to: "/dev-menu", options: .modal(.fullScreen, isDismissable: false, embedInNav: true))
                })
                Divider()
            }

            if let root = helpLinks.first, !shownHelpLinks.isEmpty {
                PrimaryButton(isAvailable: !$offlineModeViewModel.isOffline) {
                    showHelpMenu()
                } label: {
                    SideMenuItem(id: "help", image: .questionLine, title: Text("\(root.text ?? "")", bundle: .core))
                }
                .buttonStyle(ContextButton(contextColor: Brand.shared.primary))
            }

            if let mail = FaultMail() {
                Button {
                    write(mail)
                } label: {
                    SideMenuItem(id: "reportFault", image: .warningLine, title: Text("Report a Fault", bundle: .core))
                }
                .buttonStyle(ContextButton(contextColor: Brand.shared.primary))
            }

            if canActAsUser {
                PrimaryButton(isAvailable: !$offlineModeViewModel.isOffline) {
                    self.route(to: "/act-as-user", options: .modal(embedInNav: true))
                } label: {
                    SideMenuItem(id: "actAsUser", image: .userLine, title: Text("Act as User", bundle: .core))
                }
                .buttonStyle(ContextButton(contextColor: Brand.shared.primary))
            }

            if env.sessionOnScreen?.isFakeStudent != true {
                Button {
                    let dashboard = dashboard
                    env.router.dismiss(controller) {
                        let view = ChangeUserView(viewModel: ChangeUserViewModel(env: env))
                        env.router.show(CoreHostingController(view, env: env), from: dashboard, options: .modal(embedInNav: true))
                    }
                } label: {
                    SideMenuItem(id: "changeUser", image: .userLine, title: Text("Change User", bundle: .core))
                }
                .buttonStyle(ContextButton(contextColor: Brand.shared.primary))
            }

            if let session = env.sessionOnScreen, session.actAsUserID != nil {
                let logoutTitleText = session.isFakeStudent
                    ? Text("Leave Student View", bundle: .core)
                    : Text(verbatim: session.leaveChildViewMenuTitle)
                Button {
                    stopActing()
                } label: {
                    SideMenuItem(id: "logOut", image: Image("logout", bundle: .core), title: logoutTitleText)
                }
                .buttonStyle(ContextButton(contextColor: Brand.shared.primary))
            } else {
                Button {
                    handleLogout()
                } label: {
                    SideMenuItem(id: "logOut", image: Image("logout", bundle: .core), title: Text("Log Out", bundle: .core))
                }
                .buttonStyle(ContextButton(contextColor: Brand.shared.primary))
            }

            #if TEST_MENU
            Button {
                env.router.dismiss(controller) { ActAsUserWindow.openTestMenu?() }
            } label: {
                SideMenuItem(id: "testMenu", image: .settingsLine, title: Text(verbatim: "Testmeny"))
            }
            .buttonStyle(ContextButton(contextColor: Brand.shared.primary))
            #endif
        }
        .onAppear {
            helpLinks.refresh()
            permissions.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: DispatchQueue.main)) { _ in
            showDevMenu = Self.readDevMenuVisibilityFromUserDefaults()
        }
    }

    private func write(_ mail: FaultMail) {
        let dashboard = dashboard
        env.router.dismiss(controller) {
            guard let url = mail.url() else { return }
            openURL(url) { isOpen in
                if !isOpen { showAddress(of: mail, from: dashboard) }
            }
        }
    }

    /// The phone has no app for mails, so the person can write from another place.
    private func showAddress(of mail: FaultMail, from page: UIViewController) {
        let alert = UIAlertController(title: String(localized: "Report a Fault", bundle: .core), message: mail.address, preferredStyle: .alert)
        alert.addAction(AlertAction(String(localized: "Copy the Address", bundle: .core), style: .default) { _ in
            UIPasteboard.general.string = mail.address
        })
        alert.addAction(AlertAction(String(localized: "Close", bundle: .core), style: .cancel))
        env.router.show(alert, from: page, options: .modal())
    }

    func handleLogout() {
        UploadManager.shared.isUploading { isUploading in
            guard let session = self.env.sessionOnScreen else { return }
            performUIUpdate {
                let logoutBlock = {
                    self.env.router.dismiss(controller) {
                        self.env.loginDelegate?.userDidLogout(session: session)
                    }
                }
                guard isUploading, !UnsentWork.exists(of: session, env: self.env) else {
                    LogoutQuestion.ask(for: session, env: self.env, from: controller.value, logout: logoutBlock)
                    return
                }
                self.showUploadAlert {
                    logoutBlock()
                }
            }
        }
    }

    func stopActing() {
        guard let loginDelegate = env.loginDelegate, let session = AppEnvironment.shared.sessionOnScreen else { return }
        guard session.isChildView else { return loginDelegate.stopActing(as: session) }
        UnsentPages.addDiscussions(to: .nothing, env: env) { loss in
            guard AppEnvironment.shared.sessionOnScreen == session else { return }
            let question = ActAsUserOverlay.leaveQuestion(for: session, losing: loss, loginDelegate: loginDelegate)
            env.router.show(question, from: controller.value, options: .modal())
        }
    }

    func route(to: String, options: RouteOptions = .push) {
        let dashboard = self.dashboard
        env.router.dismiss(self.controller) {
            self.env.router.route(to: to, from: dashboard, options: options)
        }
    }

    func showUploadAlert(completionHandler: @escaping () -> Void) {
        let title = String(localized: "Upload in progress", bundle: .core)
        let message = String(localized: "One of your submissions is still being uploaded. Logging out might interrupt it.\nAre you sure you want to log out?", bundle: .core)
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(AlertAction(String(localized: "Yes", bundle: .core), style: .destructive) { _ in
            completionHandler()
        })
        alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel))
        env.router.show(alert, from: controller.value, options: .modal())
    }

    public func showHelpMenu() {
        guard let root = helpLinks.first, !shownHelpLinks.isEmpty else { return }

        let helpView = HelpView(helpLinks: shownHelpLinks, tapAction: { helpLink in
            guard let route = helpLink.route else { return }
            self.env.router.dismiss(controller) {
                self.route(to: route.path, options: route.options)
            }
        })
        let helpViewController = CoreHostingController(helpView)
        helpViewController.title = root.text
        env.router.show(helpViewController, from: controller.value, options: .modal(.formSheet, embedInNav: true, addDoneButton: true), analyticsRoute: "/profile/help")
    }

    private static func readDevMenuVisibilityFromUserDefaults() -> Bool {
        UserDefaults.standard.bool(forKey: "showDevMenu")
    }
}

#if DEBUG

struct SideMenuBottomSection_Previews: PreviewProvider {
    static var previews: some View {
        SideMenuBottomSection(.student)
    }
}

#endif
