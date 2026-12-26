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
import XCTest

public extension UIWindow {

    /// A window that iOS shows. The apps that host the tests have a scene, because iOS 27 demands it, and then a window without
    /// one stays off the screen. Without a frame it is as large as the screen.
    static func inTestScene(frame: CGRect? = nil) -> UIWindow {
        // The first test can begin before the app is active. One time is enough: a question of the system can keep it inactive.
        if !hasWaitedForScene {
            hasWaitedForScene = true
            waitUntil { testScene?.activationState == .foregroundActive }
        }
        guard let testScene else {
            XCTFail("The app that hosts the tests has no scene")
            return UIWindow()
        }
        let window = UIWindow(windowScene: testScene)
        window.frame = frame ?? testScene.coordinateSpace.bounds
        return window
    }

    private static var hasWaitedForScene = false

    private static var testScene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }
}
