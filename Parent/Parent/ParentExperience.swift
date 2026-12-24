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

import Core
import UIKit

var currentStudentID: String?

/// The parent's view as a building block, so that one app can open it after the login.
public enum ParentExperience {

    public static var appRouter: Router { router }

    public static func makeRootViewController(env: AppEnvironment) -> UIViewController {
        currentStudentID = env.userDefaults?.parentCurrentStudentID
        if currentStudentID == nil {
            // The colours of the children start again from the first one, as in the separate parent app.
            ColorScheme.clear()
        }
        return ParentContainerNavigationController(rootViewController: DashboardViewController.create())
    }
}
