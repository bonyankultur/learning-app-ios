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

import Combine
import UIKit
import SwiftUI

open class SyllabusTabViewController: ScreenViewTrackableHorizontalMenuViewController, ColoredNavViewProtocol, CoreWebViewLinkDelegate {
    public let titleSubtitleView = TitleSubtitleView.create()
    public var courseID: String = ""
    public var color: UIColor?
    public private(set) var env = AppEnvironment.shared
    private var context: Context?
    private var subscriptions = Set<AnyCancellable>()
    /// What the menu shows now, so that an answer without a change does not disturb a person who reads.
    private var shownPages: (viewControllers: [UIViewController], color: String?)?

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
        // It takes the prepared web view, which is gone when the page of the course has left the screen.
        _ = syllabus
        emptyPandaViewController.view.backgroundColor = .backgroundLightest
        load()

        NotificationCenter.default
            .publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                guard self?.viewIfLoaded?.window != nil else { return }
                self?.refreshIfOld()
            }
            .store(in: &subscriptions)
    }

    /// A teacher can change the syllabus at any time. So the page asks the server each time it opens, and shows the saved text until the answer comes.
    private func load() {
        settings.refresh(force: true)
        colors.refresh()
        course.refresh(force: true)
        permissions.refresh()
    }

    private func refreshIfOld() {
        guard !course.pending, !settings.pending, course.isOlderThanAMinute else { return }
        load()
    }

    open override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshIfOld()
        if #unavailable(iOS 26) {
            navigationController?.navigationBar.useContextColor(color)
        }
    }

    func update() {
        // A saved course can be without its text, as the list of courses does not have it. So only a saved text does not wait for the answer.
        let hasSavedText = course.first?.syllabusBody?.isEmpty == false && settings.first != nil
        let isPending = colors.pending || course.pending || permissions.pending || settings.pending
        // An answer can come before the page has asked for the rest, and then "no syllabus" would be a guess.
        let isAsked = colors.requested && course.requested && permissions.requested && settings.requested
        guard (isAsked && !isPending) || hasSavedText else {
            if shownPages == nil { LoadErrorView.update(in: view, isShown: false, isLoading: true) {} }
            return
        }

        // Only the settings tell if there is a summary. Without them, a course without a syllabus text looks empty.
        let isSummaryUnknown = settings.hasOnlyError && course.first?.syllabusBody?.isEmpty != false
        let hasOnlyError = course.hasOnlyError || isSummaryUnknown
        LoadErrorView.update(in: view, isShown: hasOnlyError, error: course.onlyError ?? settings.onlyError) { [weak self] in self?.load() }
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

        var newPages: [UIViewController] = []
        if course.syllabusBody?.isEmpty == false {
            newPages.append(syllabus)
        }
        if settings.first?.syllabusCourseSummary == true {
            newPages.append(summary)
        }
        if let shownPages, shownPages.color == color?.hexString, shownPages.viewControllers.elementsEqual(newPages, by: ===) {
            return
        }
        shownPages = (newPages, color?.hexString)

        layoutViewControllers()
        viewControllers = newPages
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
