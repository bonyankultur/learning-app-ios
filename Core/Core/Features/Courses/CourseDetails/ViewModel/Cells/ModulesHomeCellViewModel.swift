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

import SwiftUI

/// The first row of a course that opens with its modules.
class ModulesHomeCellViewModel: CourseDetailsCellViewModel {
    private let route: URL?

    init(course: Course, label: String, selectedCallback: @escaping () -> Void) {
        self.route = CourseDefaultView.modules.homeRoute(courseID: course.id)

        super.init(courseColor: course.color,
                   iconImage: .moduleLine,
                   label: label,
                   subtitle: nil,
                   accessoryIconType: .disclosure,
                   tabID: "home",
                   selectedCallback: selectedCallback)

        // The home row was never closed without a network, and the page itself says if it can not load.
        isSupportedOffline = true
        isAvailable = true
    }

    override func selected(environment: AppEnvironment, viewController: WeakViewController) {
        guard let route else { return }
        super.selected(environment: environment, viewController: viewController)
        environment.router.route(
            to: route,
            // The home page opens also if the modules are hidden from the list.
            userInfo: [CourseTabUrlInteractor.blockDisabledTabUserInfoKey: false],
            from: viewController,
            options: .detail
        )
    }
}
