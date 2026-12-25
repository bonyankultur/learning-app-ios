//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

import Combine
import CombineExt
import SwiftUI
import CombineSchedulers

public class AllCoursesCellViewModel: ObservableObject {
    public enum Item {
        case course(AllCoursesCourseItem)
        case group(AllCoursesGroupItem)
    }

    // MARK: - Dependencies

    private let offlineModeInteractor: OfflineModeInteractor
    private let app: AppEnvironment.App?
    private let router: Router
    private let scheduler: AnySchedulerOf<DispatchQueue>

    // MARK: - Outputs

    @Published public private(set) var item: Item
    @Published public private(set) var isCellDisabled = false

    public private(set) var isOfflineIndicatorVisible: Bool = false
    public private(set) var cellAccessibilityLabelText: String = ""

    // MARK: - Private properties

    private let isItemAvailableOffline: Bool
    private var subscriptions = Set<AnyCancellable>()

    // MARK: - Inputs

    let cellDidTap = PassthroughRelay<WeakViewController>()

    init(
        item: Item,
        offlineModeInteractor: OfflineModeInteractor,
        sessionDefaults: SessionDefaults,
        app: AppEnvironment.App?,
        router: Router,
        scheduler: AnySchedulerOf<DispatchQueue> = .main
    ) {
        self.item = item
        self.offlineModeInteractor = offlineModeInteractor
        self.app = app
        self.router = router
        self.scheduler = scheduler

        switch item {
        case let .course(course):
            isItemAvailableOffline = sessionDefaults.offlineSyncSelections.contains {
                $0.contains("courses/\(course.courseId)")
            }
        case .group:
            isItemAvailableOffline = false
        }

        setupProperties()
        setupBindings()
    }

    private func setupProperties() {
        isCellDisabled = !item.isDetailsAvailable || !calculateIsCourseEnabled(offlineModeInteractor.isOfflineModeEnabled())
        isOfflineIndicatorVisible = isItemAvailableOffline

        let offlineText = isOfflineIndicatorVisible ? String(localized: "Available offline", bundle: .core) : nil
        let publishedText = !(app == .teacher) ? nil : item.isPublished ?
            String(localized: "published", bundle: .core) :
            String(localized: "unpublished", bundle: .core)
        cellAccessibilityLabelText = [
            item.name,
            item.termName,
            item.roles,
            offlineText,
            publishedText
        ]
        .joined(separator: ", ")
    }

    private func setupBindings() {
        unowned let unownedSelf = self

        cellDidTap
            .sink { unownedSelf.router.route(to: unownedSelf.item.path, from: $0) }
            .store(in: &subscriptions)

        offlineModeInteractor
            .observeIsOfflineMode()
            .map { unownedSelf.calculateIsCourseEnabled($0) }
            .map { !unownedSelf.item.isDetailsAvailable || !$0 }
            .receive(on: scheduler)
            .assign(to: &$isCellDisabled)
    }

    private func calculateIsCourseEnabled(_ isInOfflineMode: Bool) -> Bool {
        isInOfflineMode ? isItemAvailableOffline : true
    }
}

extension AllCoursesCellViewModel.Item {
    var id: String {
        switch self {
        case let .course(course): return course.courseId
        case let .group(group): return group.id
        }
    }

    var name: String {
        switch self {
        case let .course(course): return course.name
        case let .group(group): return group.name
        }
    }

    var path: String {
        switch self {
        case let .course(course): return "/courses/\(course.courseId)"
        case let .group(group): return "/groups/\(group.id)"
        }
    }

    var termName: String? {
        switch self {
        case let .course(course): return course.termName
        case let .group(group): return group.courseTermName
        }
    }

    var roles: String? {
        switch self {
        case let .course(course): return course.roles
        case let .group(group): return group.courseRoles
        }
    }

    var isPublished: Bool {
        switch self {
        case let .course(course): return course.isPublished
        case .group: return true
        }
    }

    var isDetailsAvailable: Bool {
        switch self {
        case let .course(course): return course.isCourseDetailsAvailable
        case .group: return true
        }
    }
}
