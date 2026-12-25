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

import UIKit
import SwiftUI

open class SyllabusTabViewController: ScreenViewTrackableHorizontalMenuViewController, ColoredNavViewProtocol, CoreWebViewLinkDelegate {
    public let titleSubtitleView = TitleSubtitleView.create()
    public var courseID: String = ""
    public var color: UIColor?
    public private(set) var env = AppEnvironment.shared
    private var context: Context?

    /// The name of this page in a class. The server has one name for all, and a class has no syllabus.
    public static var homeroomTitle: String { String(localized: "Important Info", bundle: .core) }
    private var isHomeroom: Bool { DashboardCard.isHomeroom(courseID: courseID, in: env.database.viewContext) }

    open lazy var screenViewTrackingParameters = ScreenViewTrackingParameters(
        eventName: "/courses/\(courseID)/assignments/syllabus"
    )
    lazy public var viewControllers: [UIViewController] = [ syllabus, summary ]

    lazy var summary = SyllabusSummaryViewController.create(courseID: courseID, env: env)
    lazy var syllabus = SyllabusViewController.create(courseID: courseID, env: env)

    lazy var colors = env.subscribe(GetCustomColors()) { [weak self] in
        self?.update()
    }
    lazy var course = env.subscribe(GetCourse(courseID: courseID)) { [weak self] in
        self?.update()
    }
    lazy var settings = env.subscribe(GetCourseSettings(courseID: courseID)) { [weak self] in
        self?.update()
    }
    lazy var permissions = env.subscribe(GetContextPermissions(context: .course(courseID), permissions: [.manageContent, .manageCourseContentEdit])) { [weak self] in
        self?.update()
    }

    lazy var editButton = UIBarButtonItem(
        title: String(localized: "Edit", bundle: .core), style: .plain,
        target: self, action: #selector(edit)
    )

    private var emptyPandaViewController: CoreHostingController<InteractivePanda> = {
        let vc = CoreHostingController(
            InteractivePanda(
                scene: SpacePanda(),
                title: Text("No syllabus", bundle: .core),
                subtitle: Text("There is no syllabus to display.", bundle: .core)
            )
        )
        vc.view.backgroundColor = .backgroundLightest
        return vc
    }()

    public static func create(context: Context?, courseID: String, env: AppEnvironment) -> SyllabusTabViewController {
        let controller = SyllabusTabViewController(nibName: nil, bundle: nil)
        controller.courseID = courseID
        controller.context = context
        controller.env = env
        return controller
    }

    open override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        let title = isHomeroom ? Self.homeroomTitle : String(localized: "Course Syllabus", bundle: .core)
        if #available(iOS 26, *) {
            navigationItem.title = title
        } else {
            setupTitleViewInNavbar(title: title)
        }
        view.backgroundColor = UIColor.backgroundLightest
        emptyPandaViewController.view.backgroundColor = .backgroundLightest
        load()
    }

    private func load() {
        settings.refresh()
        colors.refresh()
        course.refresh()
        permissions.refresh()
    }

    open override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if #unavailable(iOS 26) {
            navigationController?.navigationBar.useContextColor(color)
        }
    }

    func update() {
        guard !colors.pending,
              !course.pending,
              !permissions.pending,
              !settings.pending
        else { return }

        // Only the settings tell if there is a summary. Without them, a course without a syllabus text looks empty.
        let isSummaryUnknown = settings.hasOnlyError && course.first?.syllabusBody?.isEmpty != false
        let hasOnlyError = course.hasOnlyError || isSummaryUnknown
        LoadErrorView.update(in: view, isShown: hasOnlyError) { [weak self] in self?.load() }
        guard !hasOnlyError, let course = course.first else { return }

        if #available(iOS 26, *) {
            navigationItem.subtitle = course.nameWithClass
            // Without it the line under the chosen part is plain blue.
            color = course.color
        } else {
            updateNavBar(subtitle: course.nameWithClass, color: course.color)
        }

        if permissions.first?.manageContent == true || permissions.first?.manageCourseContentEdit == true {
            editButton.accessibilityIdentifier = "Syllabus.editButton"
            navigationItem.rightBarButtonItem = editButton
        }

        layoutViewControllers()
        viewControllers = []
        if course.syllabusBody?.isEmpty == false {
            viewControllers.append(syllabus)
        }
        if settings.first?.syllabusCourseSummary == true {
            viewControllers.append(summary)
        }
        if viewControllers.isEmpty {
            addChild(emptyPandaViewController)
            emptyPandaViewController.didMove(toParent: self)
            view.addSubview(emptyPandaViewController.view)
            emptyPandaViewController.view.pin(inside: view)
        } else if emptyPandaViewController.parent != nil, emptyPandaViewController.view.superview != nil {
            emptyPandaViewController.removeFromParent()
            emptyPandaViewController.view.removeFromSuperview()
        }
        updateFrames()
        reload()
    }

    @objc private func edit() {
        env.router.route(
            to: "\(context?.pathComponent ?? "")/syllabus/edit", from: self, options: .modal(isDismissable: false, embedInNav: true))
    }
}

extension SyllabusTabViewController: HorizontalPagedMenuDelegate {
    public var menuItemSelectedColor: UIColor? { color }

    public func accessibilityIdentifier(at: IndexPath) -> String {
        return viewControllers.count > at.row && viewControllers[at.row] === syllabus
            ? "Syllabus.syllabusMenuItem"
            : "Syllabus.assignmentsMenuItem"
    }

    public func menuItemTitle(at: IndexPath) -> String {
        guard viewControllers.count > at.row, viewControllers[at.row] === syllabus else {
            return String(localized: "Summary", bundle: .core)
        }
        return isHomeroom ? Self.homeroomTitle : String(localized: "Syllabus", bundle: .core)
    }
}
