//
// This file is part of a modified copy of Canvas.
// Copyright (C) 2026-present  The contributors of this copy.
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
import UserNotifications

/// iOS 27 stops an app at its start if it was built with Xcode 27 and has no scene.
/// The app has one window, and `StudentAppDelegate` owns it. This class only tells the app delegate what happens to it.
class StudentSceneDelegate: UIResponder, UIWindowSceneDelegate {

    private var appDelegate: StudentAppDelegate? { UIApplication.shared.delegate as? StudentAppDelegate }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene, let appDelegate, let window = appDelegate.window else { return }
        window.windowScene = windowScene
        window.frame = windowScene.coordinateSpace.bounds

        // The system can take the scene away in the background and give it back later. The person then continues where they were.
        if window.rootViewController == nil {
            if let response = connectionOptions.notificationResponse {
                appDelegate.chooseAccount(for: response)
            }
            appDelegate.showFirstScreen()
        } else {
            window.makeKeyAndVisible()
        }
        open(connectionOptions.urlContexts)
        connectionOptions.userActivities.forEach { self.scene(scene, continue: $0) }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        open(URLContexts)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        _ = appDelegate?.application(.shared, continue: userActivity, restorationHandler: { _ in })
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        appDelegate?.applicationDidBecomeActive(.shared)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        appDelegate?.applicationDidEnterBackground(.shared)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        appDelegate?.applicationWillEnterForeground(.shared)
    }

    private func open(_ contexts: Set<UIOpenURLContext>) {
        for context in contexts {
            var options: [UIApplication.OpenURLOptionsKey: Any] = [:]
            options[.sourceApplication] = context.options.sourceApplication
            _ = appDelegate?.application(.shared, open: context.url, options: options)
        }
    }
}
