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
import ParentKit
import TeacherKit
import UIKit

/// Gives the app the view of one person, and takes it away before the next person.
/// The teacher's and the parent's view come from their own apps, with their own routes.
struct RoleView {
    let environment: AppEnvironment

    func apply(_ role: AppRole) {
        switch role {
        case .student:
            environment.app = .student
            environment.router = academicRouter
        case .teacher:
            environment.app = .teacher
            environment.router = TeacherExperience.appRouter
        case .parent:
            environment.app = .parent
            environment.router = ParentExperience.appRouter
        }
    }

    /// - returns: Nil for a student. The tabs of the student's view need more than the role, see StudentAppDelegate.
    func makeRootViewController(for role: AppRole) -> UIViewController? {
        apply(role)
        switch role {
        case .student:
            return nil
        case .teacher:
            return TeacherExperience.makeRootViewController()
        case .parent:
            ParentExperience.loadWebLimit(env: environment)
            return ParentExperience.makeRootViewController(env: environment)
        }
    }

    /// The next person can have another role.
    func reset() {
        environment.k5.userDidLogout()
        apply(.student)
    }
}
