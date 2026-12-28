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

import Combine
import SwiftUI

public class CourseDetailsViewModel: ObservableObject {
    public enum ViewModelState<T: Equatable>: Equatable {
        case loading
        case empty(title: String, message: String)
        case data(T)
    }

    /// Tells the teacher's view that the attendance of this class is one tap away. Its server needs a moment to open.
    public static var attendanceIsNear: ((Context, CourseNavigationTool) -> Void)?

    public lazy var selectionViewModel = ListSelectionViewModel(defaultSelection: (showHome ? 0 : nil))
    public let splitModeObserver = SplitViewModeObserver()
    public let headerViewModel = CourseDetailsHeaderViewModel()
    @Published public private(set) var state: ViewModelState<[CourseDetailsCellViewModel]> = .loading
    @Published public private(set) var courseColor: UIColor = .clear
    @Published public private(set) var homeLabel: String?
    @Published public private(set) var homeSubLabel: String?
    @Published public private(set) var homeRoute: URL?
    @Published public private(set) var showHome: Bool
    /// The first row of a course that opens with its modules. It looks like the rows below it. Nil if the course has another home page.
    @Published private(set) var modulesHomeCell: CourseDetailsCellViewModel?
    @Published private(set) var isHomeroom = false
    @Published private(set) var isNotUpdated = false
    /// The courses of a class. Empty when this course is not a class.
    @Published private(set) var homeroomCourses: [DashboardCard] = []
    @Published private(set) var isForSmallChildren = false

    @available(iOS, deprecated: 26)
    public let legacyHeaderViewModel = LegacyCourseDetailsHeaderViewModel()

    public var showSettings: Bool { isTeacher }
    public var showStudentView: Bool { isTeacher }
    public var courseName: String { course.first?.name ?? "" }
    public var navigationBarTitle: String {
        // The code of a class and its courses is a grouping key, not a text for people.
        isInHomeroom ? courseName : course.first?.courseCode ?? ""
    }
    public var settingsRoute: URL? {
        guard let course = course.first else { return nil }
        return URL(string: "courses/\(course.id)/settings")
    }
    public var courseID: String {
        course.first?.id ?? ""
    }

    private let env = AppEnvironment.shared
    private var isTeacher: Bool { env.app == .teacher }
    private let context: Context
    private var attendanceTool: CourseNavigationTool?
    /// From an earlier answer, for the time in which the server has not answered yet.
    private var savedAttendanceToolID: String?
    private var attendanceToolID: String? { attendanceTool?.id ?? savedAttendanceToolID }
    private var attendanceToolRequest: APITask?
    private var isAttendanceToolKnown = false
    private var isOnScreen = false
    private var preparedSyllabusWebView: PreparedSyllabusWebView?
    private lazy var customGradeStatuses = env.subscribe(GetCustomGradeStatuses(courseID: context.id))
    private lazy var colors = env.subscribe(GetCustomColors())
    private lazy var course = env.subscribe(GetCourse(courseID: context.id)) { [weak self] in
        self?.courseDidUpdate()
    }
    private lazy var dashboardCards = env.subscribe(GetDashboardCards()) { [weak self] in
        self?.updateHomeroomCourses()
    }
    private var isInHomeroom: Bool {
        let cards = dashboardCards.all
        return cards.homerooms.contains { $0.id == context.id } || homeroomOfCourse != nil
    }
    /// The class that this course belongs to.
    private var homeroomOfCourse: DashboardCard? {
        let cards = dashboardCards.all
        return cards.homerooms.first { homeroom in
            cards.courses(inHomeroom: homeroom).contains { $0.id == context.id }
        }
    }
    private lazy var tabs = env.subscribe(GetContextTabs(context: context)) { [weak self] in
        self?.updateTabs()
    }
    private lazy var permissions = env.subscribe(GetContextPermissions(context: context, permissions: [.useStudentView])) { [weak self] in
        self?.updateTabs()
    }

    private var subscriptions = Set<AnyCancellable>()
    private let offlineModeInteractor: OfflineModeInteractor

    public init(context: Context, offlineModeInteractor: OfflineModeInteractor) {
        self.context = context
        self.offlineModeInteractor = offlineModeInteractor
        self.showHome = AppEnvironment.shared.app != .teacher
        bindSplitViewModeObserverToSelectionManager()
        bindCellSelectionStateToCellViewModels()
        refreshWhenAppReturns()
    }

    // MARK: - Preview Support

#if DEBUG

    init(state: ViewModelState<[CourseDetailsCellViewModel]>) {
        self.state = state
        self.context = .course("1")
        self.showHome = AppEnvironment.shared.app != .teacher
        self.offlineModeInteractor = OfflineModeInteractorMock()
    }

#endif

    // MARK: Preview Support -

    public func viewDidAppear() {
        selectionViewModel.viewDidAppear()
        markOpenRow()
        headerViewModel.viewDidAppear()
        legacyHeaderViewModel.viewDidAppear()
        isOnScreen = true
        prepareSyllabus()
        // A teacher can change the course at any time. So the page asks the server each time it opens, and shows the saved rows until the answer comes.
        load(force: !tabs.requested || isOld)
    }

    public func viewDidDisappear() {
        isOnScreen = false
        preparedSyllabusWebView = nil
    }

    /// What the page says when it has no rows to show.
    var loadFailure: LoadFailure { LoadFailure(tabs.error) }

    public func retryAfterError() {
        state = .loading
        Task {
            await refresh()
        }
    }

    // MARK: - Private Methods

    private var isOld: Bool { !tabs.pending && tabs.isOlderThanAMinute }

    private func load(force: Bool) {
        requestAttendanceTool()
        permissions.refresh()
        customGradeStatuses.refresh()
        course.refresh(force: force)
        colors.refresh()
        tabs.refresh(force: force)
        dashboardCards.refresh(force: force)
    }

    private func refreshWhenAppReturns() {
        NotificationCenter.default
            .publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                guard let self, self.isOnScreen, self.isOld else { return }
                self.load(force: true)
            }
            .store(in: &subscriptions)
    }

    private func bindCellSelectionStateToCellViewModels() {
        selectionViewModel.selectedIndexPublisher
            .sink { [weak self] selectedIndex in
                guard let self = self, case .data(let cellViewModels) = self.state else { return }
                self.updateCellSelectionStates(on: cellViewModels, selectedIndex: selectedIndex)
            }
            .store(in: &subscriptions)
    }

    private func bindSplitViewModeObserverToSelectionManager() {
        splitModeObserver.isCollapsed
            .sink { [weak self] isCollapsed in
                self?.selectionViewModel.isSplitViewCollapsed.send(isCollapsed)
                self?.markOpenRow()
            }
            .store(in: &subscriptions)
    }

    private func markOpenRow() {
        guard let split = splitModeObserver.splitViewController, !split.isCollapsed else { return }
        markRow(openIn: split.detailNavigationController)
    }

    /// The choice of a row is forgotten each time that this page appears, for example when the left column opens again. But the page is
    /// still open beside it then.
    func markRow(openIn detail: UINavigationController?) {
        guard case .data(let cellViewModels) = state else { return }
        let index = cellViewModels.firstIndex { cell in
            // The syllabus can also be the home page of a course, and then the first row has the mark.
            cell.isOpen(in: detail) && !(showHome && cell is SyllabusCellViewModel)
        }
        if let index { selectionViewModel.cellTapped(at: index + (showHome ? 1 : 0)) }
    }

    private func updateCellSelectionStates(on cells: [CourseDetailsCellViewModel], selectedIndex: Int?) {
        for (index, cell) in cells.enumerated() {
            // if home cell is shown we increase the cell index since the home cell is managed outside of this array
            let cellIndex = index + (showHome ? 1 : 0)
            cell.isHighlighted = (selectedIndex == cellIndex)
        }
        modulesHomeCell?.isHighlighted = (selectedIndex == 0)
    }

    private func updateCellOfflineSupport(on cells: [CourseDetailsCellViewModel]) {
        guard let offlineSelectionsForCourse = env.userDefaults?.offlineSyncSelections else {
            return
        }

        let wholeCourseSelected = offlineSelectionsForCourse.contains("courses/\(courseID)")

        if wholeCourseSelected {
            let offlineTabs = TabName.OfflineSyncableTabs.map { $0.rawValue }

            cells.forEach {
                $0.isSupportedOffline = offlineTabs.contains($0.tabID)
            }

            return
        }

        cells.forEach { cell in
            if offlineSelectionsForCourse.contains("courses/\(courseID)/tabs/\(cell.tabID)") {
                cell.isSupportedOffline = true
            }
        }
    }

    private func courseDidUpdate() {
        guard let course = course.first else { return }
        headerViewModel.courseUpdated(course)
        legacyHeaderViewModel.courseUpdated(course)
        courseColor = course.color
        isForSmallChildren = course.isForSmallChildren
        updateHomeroomCourses()
        setupHome(course: course)
        // The first page of the course decides which row is the first.
        updateTabs()
    }

    private func updateHomeroomCourses() {
        headerViewModel.homeroomName = homeroomOfCourse?.shortName
        let cards = dashboardCards.all
        guard let homeroom = cards.homerooms.first(where: { $0.id == context.id }) else { return }
        homeroomCourses = cards.courses(inHomeroom: homeroom)
        // A class has no lessons of its own, so it has no home page.
        showHome = false
        if !isHomeroom {
            isHomeroom = true
            // The cards can come after the tabs, and a class names and filters its rows in its own way.
            updateTabs()
        }
    }

    private func setupHome(course: Course) {
        // Even if there's no home view for the course we still want to reset the split detail view when moving back/to the course details
        if !showHome {
            // We need to drop the # from color otherwise it will be treated as the fragment of the url and not the value of contextColor
            homeRoute = URL(string: "/empty?contextColor=\(courseColor.hexString.dropFirst())")
            return
        }

        guard let defaultView = course.defaultView else { return }

        // The row has the title of the modules itself, so a second line would say the same.
        homeSubLabel = defaultView == .modules ? nil : defaultView.homeSubLabel
        let homeRoute = defaultView.homeRoute(courseID: course.id)

        if self.homeRoute != homeRoute {
            self.homeRoute = homeRoute
        }
    }

    private func updateTabs() {
        guard let course = course.first, tabs.requested, !tabs.hasNextPage else { return }

        if tabs.hasOnlyError {
            state = .empty(
                title: String(localized: "Something went wrong", bundle: .core),
                message: String(localized: "There was an unexpected error. Please try again.", bundle: .core)
            )
            return
        }
        // Saved rows are on the screen at once. Without them the page waits for the answer.
        guard !tabs.isEmpty || !tabs.pending else { return }
        let openTabID = selectedTabID

        var tabs = tabs
            .all
            .filteredTabsForCourseHome(isStudent: !isTeacher, isHomeroom: isHomeroom)
            .filter({ $0.name != .search }) // Remove Smart Search

        if let index = tabs.firstIndex(where: { $0.id == "home" }) {
            let homeTab = tabs.remove(at: index)
            homeLabel = homeTab.label
        }
        // A class has one mark for each student and day. So the attendance is only on its page, not on the pages of its courses.
        if !(isTeacher && isHomeroom), let attendanceToolID {
            tabs.removeAll { $0.id == "context_external_tool_" + attendanceToolID }
        }
        if !isAttendanceToolKnown {
            // One of the tools can be the attendance, which has a row of its own or none. They come when the server has said which one it is.
            tabs.removeAll { $0.id.hasPrefix("context_external_tool_") }
        }
        updateModulesHome(course: course, tabs: &tabs)

        var cellViewModels: [CourseDetailsCellViewModel] = tabs.enumerated().map { index, tab in
            let selectionCallback: () -> Void = { [weak self] in
                guard let self = self else { return }
                // if home cell is shown we increase the cell index since the home cell is managed outside of this array
                self.selectionViewModel.cellTapped(at: index + (self.showHome ? 1 : 0))
            }
            return tab.toCellViewModel(
                attendanceToolID: attendanceToolID,
                course: course,
                isHomeroom: isHomeroom,
                cellSelectionAction: selectionCallback
            )
        }

        // Student View opens the upstream maker's other app. A school with its own app has only this one.
        if permissions.first?.useStudentView == true, SchoolLogin.current == nil {
            let studentViewCellModel = StudentViewCellViewModel(course: course)
            cellViewModels.append(studentViewCellModel)
        }

        updateCellSelectionStates(on: cellViewModels, selectedIndex: selectionViewModel.selectedIndex)
        updateCellOfflineSupport(on: cellViewModels)
        state = .data(cellViewModels)
        if !self.tabs.pending { isNotUpdated = self.tabs.isNotUpdated }

        if let index = cellViewModels.firstIndex(where: { $0.tabID == openTabID }) {
            // The open row can have another place in the new list.
            selectionViewModel.cellTapped(at: index + (showHome ? 1 : 0))
        }
        markOpenRow()
        if let attendanceTool, cellViewModels.contains(where: { $0 is AttendanceCellViewModel }) {
            Self.attendanceIsNear?(context, attendanceTool)
        }
        prepareSyllabus()
    }

    /// Once each time the page comes on the screen, if a student can open the syllabus from here.
    private func prepareSyllabus() {
        guard isOnScreen, !isTeacher, preparedSyllabusWebView == nil, case .data(let cellViewModels) = state else { return }
        let isSyllabusHome = showHome && course.first?.defaultView == .syllabus
        guard isSyllabusHome || cellViewModels.contains(where: { $0 is SyllabusCellViewModel }) else { return }
        preparedSyllabusWebView = PreparedSyllabusWebView()
    }

    private var selectedTabID: String? {
        guard case .data(let cellViewModels) = state else { return nil }
        return cellViewModels.first { $0.isHighlighted }?.tabID
    }

    /// If a course opens with its modules, they are the first row and have their own name, because nobody looks for files behind "Home".
    /// A second row for them would say nothing new. A class has a page of its own, so nothing changes there.
    private func updateModulesHome(course: Course, tabs: inout [Tab]) {
        guard course.defaultView == .modules, !isHomeroom else {
            modulesHomeCell = nil
            return
        }

        // The server can hide this row from the list, because the first page shows the modules already.
        let modulesTab = self.tabs.first { $0.name == .modules }
        tabs.removeAll { $0.name == .modules }

        guard showHome else {
            // A teacher has no home row.
            if let modulesTab { tabs.insert(modulesTab, at: 0) }
            return
        }

        let label = modulesTab?.label ?? String(localized: "Modules", bundle: .core)
        homeLabel = label
        if modulesHomeCell?.label != label || modulesHomeCell?.courseColor != course.color {
            modulesHomeCell = ModulesHomeCellViewModel(course: course, label: label) { [weak self] in
                self?.selectionViewModel.cellTapped(at: 0)
            }
        }
    }

    // MARK: Attendance Tool

    private func requestAttendanceTool() {
        guard attendanceToolRequest == nil else { return }
        let request = GetCourseNavigationToolsRequest(courseContextsCodes: [context.canvasContextID])
        // Those of the person who asks. Another one can be on the screen when the answer comes.
        let defaults = AppEnvironment.shared.userDefaults
        // With a weak connection the answer can take a minute, and a teacher with a hurt child must not wait for it.
        if !isAttendanceToolKnown, let savedID = defaults?.attendanceToolIDs[context.canvasContextID] {
            savedAttendanceToolID = savedID
            isAttendanceToolKnown = true
        }
        attendanceToolRequest = AppEnvironment.shared.api.makeRequest(request) { [weak self] tools, _, _ in
            performUIUpdate {
                self?.handleAttendanceToolResponse(tools, defaults: defaults)
            }
        }
    }

    /// - parameter tools: Nil if the request failed. Then the last known tool stays, also the one from before the app was started.
    private func handleAttendanceToolResponse(_ tools: [CourseNavigationTool]?, defaults: SessionDefaults?) {
        attendanceToolRequest = nil
        isAttendanceToolKnown = true
        if let tools {
            attendanceTool = tools.first { $0.isAttendance }
            savedAttendanceToolID = nil
            var defaults = defaults
            defaults?.attendanceToolIDs[context.canvasContextID] = attendanceTool?.id
        } else {
            savedAttendanceToolID = defaults?.attendanceToolIDs[context.canvasContextID]
        }
        updateTabs()
    }
}

extension CourseDetailsViewModel {

    public func refresh() async {
        requestAttendanceTool()
        permissions.refresh(force: true)
        customGradeStatuses.refresh(force: true)
        colors.refresh(force: true)
        course.refresh(force: true)
        dashboardCards.refresh(force: true)
        return await withCheckedContinuation { continuation in
            tabs.refresh(force: true) { _ in
                continuation.resume()
            }
        }
    }
}
