//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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

class AttendanceCellViewModel: CourseDetailsCellViewModel {
    private let route: String

    public init(tab: Tab, course: Course, attendanceToolID: String, selectedCallback: @escaping () -> Void) {
        self.route = "/courses/\(course.id)/attendance/" + attendanceToolID

        super.init(courseColor: course.color,
                   iconImage: .attendance,
                   label: tab.label,
                   subtitle: nil,
                   accessoryIconType: .disclosure,
                   tabID: tab.id,
                   selectedCallback: selectedCallback)
    }

    public override func selected(environment: AppEnvironment, viewController: WeakViewController) {
        super.selected(environment: environment, viewController: viewController)
        let split = viewController.value.splitViewController
        if split?.isCollapsed == false, isOpen(in: split?.detailNavigationController) { return }
        environment.router.route(to: route, from: viewController, options: .detail)
    }

    /// The page stands beside this row on an iPad. A new one would forget the day and the group that the teacher has chosen.
    override func isOpen(in detail: UINavigationController?) -> Bool {
        detail?.topViewController?.openedAddress?.path == route
    }
}
