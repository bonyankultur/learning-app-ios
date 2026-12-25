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
import Core

class CourseDetailsViewController: HorizontalMenuViewController {
    private var gradesViewController: UIViewController!
    private var frontPageViewController: CoreWebViewController?
    private var syllabusViewController: Core.SyllabusViewController!
    private var summaryViewController: Core.SyllabusSummaryViewController!
    var courseID: String = ""
    private var studentID = StudentID("")
    var viewControllers: [UIViewController] = []
    var readyToLayoutTabs: Bool = false
    var didLayoutTabs: Bool = false
    private(set) var env = AppEnvironment.shared
    private(set) lazy var titleSubtitleView: TitleSubtitleView = {
        let titleView = TitleSubtitleView.create()
        titleView.keepsEndOfTitle = true
        return titleView
    }()
    var replyButton: FloatingButton?
    var replyStarted: Bool = false

    enum MenuItem {
        case grades, frontPage, syllabus, summary
    }
    /// One for each view controller. A page can be missing, so its place in the menu does not tell what it is.
    private var menuItems: [MenuItem] = []
    /// A class has no results of its own, and its syllabus holds practical information.
    private var isHomeroom: Bool { settings.first?.isHomeroom == true }

    lazy var customStatuses = env.subscribe(GetCustomGradeStatuses(courseID: courseID))

    lazy var student = env.subscribe(GetSearchRecipients(context: .course(courseID), userID: studentID.raw)) { [weak self] in
        self?.messagingReady()
    }

    lazy var teachers = env.subscribe(GetSearchRecipients(context: .course(courseID), qualifier: .teachers)) { [weak self] in
        self?.messagingReady()
    }

    lazy var courses = env.subscribe(GetCourse(courseID: courseID)) { [weak self] in
        self?.courseReady()
    }

    lazy var settings = env.subscribe(GetCourseSettings(courseID: courseID)) { [weak self] in
        self?.courseReady()
    }

    lazy var frontPages = env.subscribe(GetFrontPage(context: .course(courseID))) { [weak self] in
        self?.courseReady()
    }

    lazy var tabs = env.subscribe(GetContextTabs(context: .course(courseID))) { [weak self] in
        self?.courseReady()
    }

    static func create(courseID: String, studentID: String, env: AppEnvironment) -> CourseDetailsViewController {
        let controller = CourseDetailsViewController(nibName: nil, bundle: nil)
        controller.courseID = courseID
        controller.studentID = StudentID(studentID)
        controller.env = env
        return controller
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundLightest
        navigationController?.setNavigationBarHidden(false, animated: true)
        if #unavailable(iOS 26) {
            navigationController?.navigationBar.useContextColor(SchoolColor.tappable)
            self.navigationItem.backBarButtonItem = UIBarButtonItem(title: String(localized: "Back", bundle: .parent), style: .plain, target: nil, action: nil)
        }

        delegate = self
        load()
    }

    private func load() {
        customStatuses.refresh()
        courses.refresh(force: true)
        frontPages.refresh(force: true)
        tabs.refresh(force: true)
        student.refresh()
        teachers.refresh()
        settings.refresh(force: true)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        readyToLayoutTabs = true
        courseReady()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        makeRoomForMessageButton()
    }

    /// Each page ends above the button, so its last row can scroll free of it. A web page, a table and a SwiftUI page all follow this.
    private func makeRoomForMessageButton() {
        guard let replyButton else { return }
        let end = view.bounds.maxY - view.safeAreaInsets.bottom
        let room = max(0, end - replyButton.frame.minY + FloatingButton.gapAbove)
        for page in viewControllers where abs(page.additionalSafeAreaInsets.bottom - room) > 0.5 {
            page.additionalSafeAreaInsets.bottom = room
        }
    }

    override func setupPages() {
        super.setupPages()
        // This is to prevent the swipe to back gesture interfering with the collectionview horizontal scroll when on the first page
        pages?.bounces = false
    }

    func configureGrades() {
        let targetEnv = gradesTargetEnvironment()

        gradesViewController = GradeListAssembly.makeGradeListViewController(
            env: targetEnv,
            courseID: courseID,
            userID: studentID.value(for: targetEnv)
        )
        viewControllers.append(gradesViewController)
        menuItems.append(.grades)
    }

    private func gradesTargetEnvironment() -> AppEnvironment {
        guard env.isRoot,
              let shardID = courseID.shardID,
              let gradesTab = tabs.first(where: { $0.name == .grades })
        else { return env }

        return AppEnvironment
            .resolved(for: gradesTab.fullURL, contextShardID: shardID)
    }

    func configureSyllabus() {
        syllabusViewController = Core.SyllabusViewController.create(courseID: courseID, env: env)
        viewControllers.append(syllabusViewController)
        menuItems.append(.syllabus)
    }

    func configureSummary() {
        summaryViewController = Core.SyllabusSummaryViewController.create(courseID: courseID, colorDelegate: self, env: env)
        viewControllers.append(summaryViewController)
        menuItems.append(.summary)
    }

    func configureFrontPage() {
        let vc = CoreWebViewController()
        vc.webView.resetEnvironment(env)
        vc.webView.setupStudioFeatures(context: .course(courseID), env: env)
        vc.webView.loadHTMLString(frontPages.first?.body ?? "", baseURL: frontPages.first?.htmlURL)
        frontPageViewController = vc
        viewControllers.append(vc)
        menuItems.append(.frontPage)
    }

    func configureComposeMessageButton() {
        let buttonSize: CGFloat = 56
        let margin: CGFloat = 16
        let bottomMargin: CGFloat = 50

        replyButton = FloatingButton(frame: CGRect(x: 0, y: 0, width: buttonSize, height: buttonSize))
        replyButton?.configuration = UIButton.Configuration.plain()
        replyButton?.accessibilityLabel = String(localized: "Compose Message", bundle: .parent)
        replyButton?.accessibilityIdentifier = "Grades.composeMessageButton"
        replyButton?.accessibilityTraits.insert(.header)
        replyButton?.setImage(UIImage.emailSolid, for: .normal)
        replyButton?.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        replyButton?.tintColor = SchoolColor.onTappable
        replyButton?.backgroundColor = SchoolColor.tappable
        if let replyButton = replyButton { view.addSubview(replyButton) }

        let metrics: [String: CGFloat] = ["buttonSize": buttonSize, "margin": margin, "bottomMargin": bottomMargin]
        replyButton?.addConstraintsWithVFL("H:[view(buttonSize)]-(margin)-|", metrics: metrics)
        replyButton?.addConstraintsWithVFL("V:[view(buttonSize)]-(bottomMargin)-|", metrics: metrics)
        replyButton?.addTarget(self, action: #selector(actionReplyButtonClicked(_:)), for: .primaryActionTriggered)
    }

    func courseReady() {
        LoadErrorView.update(in: view, isShown: courses.hasOnlyError) { [weak self] in self?.load() }
        title = courses.first?.nameWithClass
        titleSubtitleView.show(title: title, in: navigationItem)
        let pending = courses.pending || frontPages.pending || tabs.pending || settings.pending
        if !pending, readyToLayoutTabs, !didLayoutTabs, let course = courses.first {
            didLayoutTabs = true
            let showSyllabus = shouldShowSyllabus(of: course)

            if !isHomeroom || !showSyllabus {
                configureGrades()
            }

            if let page = frontPages.first, !page.body.isEmpty {
                configureFrontPage()
            }

            let showSummary = settings.first?.syllabusCourseSummary == true

            if showSyllabus {
                configureSyllabus()
                if showSummary { configureSummary() }
            }

            if #available(iOS 26, *), itemCount <= 1 {
                // Set the toolbar background if the tab switcher is not present to match the Grade Screen's header
                navigationItem.setNavigationBarBackground(to: .backgroundLight)
            }

            layoutViewControllers()
            configureComposeMessageButton()
        }
    }

    private func shouldShowSyllabus(of course: Course) -> Bool {
        let hasTab = course.defaultView == .syllabus || tabs.contains { $0.id == "syllabus" }
        return hasTab && course.syllabusBody?.isEmpty == false
    }

    func messagingReady() {
        guard let course = courses.first else { return }
        let pending = teachers.pending || student.pending
        if !pending && replyStarted {
            let name = student.first?.fullName ?? ""
            let page = menuItems[safeIndex: selectedIndexPath.row].flatMap(nameInSubject)
            let subject = MessageSubject.text(child: name, course: course, page: page)
            let template = String(localized: "Regarding: %@, %@", bundle: .parent, comment: "Regarding <John Doe>, [link to grades or syllabus]")
            let options = ComposeMessageOptions(
                disabledFields: .init(
                    contextDisabled: true
                ),
                fieldsContents: .init(
                    selectedContext: .init(course: course),
                    subjectText: subject
                ),
                extras: .init(
                    hiddenMessage: String.localizedStringWithFormat(template, name, associatedTabConversationLink()),
                    autoTeacherSelect: true,
                    teachersOfStudentID: studentID.raw
                )
            )
            let composeController = ComposeMessageAssembly.makeComposeMessageViewController(options: options, env: env)
            env.router.show(composeController, from: self, options: .modal(isDismissable: false, embedInNav: true), analyticsRoute: "/conversations/compose")

            replyButton?.isEnabled = true
        }
    }

    /// Nil if the page is the course itself: its front page, or the only page, which then has no name on the screen.
    func nameInSubject(of menuItem: MenuItem) -> String? {
        guard menuItems.count > 1 else { return nil }
        switch menuItem {
        case .frontPage: return nil
        case .grades: return String(localized: "Grades", bundle: .parent)
        case .syllabus, .summary: return syllabusTitle
        }
    }

    private var syllabusTitle: String {
        isHomeroom ? SyllabusTabViewController.homeroomTitle : String(localized: "Syllabus", bundle: .parent)
    }

    private func associatedTabConversationLink() -> String {
        let na = String(localized: "n/a", bundle: .parent)
        guard let menuItem = menuItems[safeIndex: selectedIndexPath.row] else { return na }
        guard let baseURL = env.currentSession?.baseURL, var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: true) else { return na }
        switch menuItem {
        case .grades:
            components.path = "/courses/\(courseID)/grades/\(studentID)"
            return components.url?.absoluteString ?? na
        case .frontPage:
            if let page = frontPages.first, !page.body.isEmpty,
                let htmlURL = page.htmlURL {
                components.path = htmlURL.path
                return components.url?.absoluteString ?? na
            }
            return na
        case .syllabus, .summary:
            if let syllabusTab = tabs.first(where: { $0.id == "syllabus" }),
                courses.first?.syllabusBody?.isEmpty == false,
                let htmlURL = syllabusTab.htmlURL {
                components.path = htmlURL.path
                return components.url?.absoluteString ?? na
            }
            return na
        }
    }

    @IBAction func actionReplyButtonClicked(_ sender: UIButton) {
        sender.isEnabled = false
        replyStarted = true
        messagingReady()
    }
}

extension CourseDetailsViewController: ColorDelegate {
    var iconColor: UIColor? {
        return SchoolColor.tappable
    }
}

extension CourseDetailsViewController: HorizontalPagedMenuDelegate {
    func accessibilityIdentifier(at: IndexPath) -> String {
        guard let menuItem = menuItems[safeIndex: at.row] else { return "" }
        var identifier: String
        switch menuItem {
        case .grades: identifier = "grades"
        case .frontPage: identifier = "frontPage"
        case .syllabus: identifier = "syllabus"
        case .summary: identifier = "summary"
        }
        return "CourseDetail.\(identifier)MenuItem"
    }

    var menuItemSelectedColor: UIColor? {
        return SchoolColor.tappable
    }

    func menuItemTitle(at: IndexPath) -> String {
        guard let menuItem = menuItems[safeIndex: at.row] else { return "" }
        switch menuItem {
        case .grades:
            return String(localized: "Grades", bundle: .parent)
        case .frontPage:
            return String(localized: "Front Page", bundle: .parent)
        case .syllabus:
            return syllabusTitle
        case .summary:
            return String(localized: "Summary", bundle: .parent)
        }
    }

    func didSelectMenuItem(at: IndexPath) {
        guard let menuItem = menuItems[safeIndex: at.row] else { return }

        let targetVC: UIViewController? = switch menuItem {
        case .grades:
            gradesViewController
        case .frontPage:
            frontPageViewController
        case .syllabus:
            syllabusViewController
        case .summary:
            summaryViewController
        }

        if let vc = targetVC {
            UIAccessibility.post(notification: .screenChanged, argument: vc)
        } else {
            let itemView = viewForMenuItem(at: at)
            UIAccessibility.post(notification: .screenChanged, argument: itemView)
        }
    }
}
