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

@testable import Core
import XCTest

class CourseDetailsViewModelTests: CoreTestCase {
    private let mockOfflineModeInteractor = OfflineModeInteractorMock()

    override func setUp() {
        super.setUp()
        mockOfflineModeInteractor.mockIsInOfflineMode.accept(false)
    }

    func test_state_whenTeacherOpensClassWithAttendanceTool_shouldHaveAttendanceRow() {
        let cells = cellsWithAttendanceTool(app: .teacher, isClass: true)

        XCTAssertEqual(cells?.map(\.label), ["some people", "some attendance", "Student View"])
        XCTAssertEqual(cells?[1] is AttendanceCellViewModel, true)
    }

    func test_state_whenCourseIsNotAClass_shouldHaveNoAttendanceRow() {
        let cells = cellsWithAttendanceTool(app: .teacher, isClass: false)

        XCTAssertEqual(cells?.map(\.label), ["some people", "Student View"])
    }

    func test_attendanceIsNear_whenThereIsARow_shouldBeCalled() {
        XCTAssertEqual(toolsThatAreNear(isClass: true).last, "2")
    }

    func test_attendanceIsNear_whenThereIsNoRow_shouldNotBeCalled() {
        XCTAssertEqual(toolsThatAreNear(isClass: false), [])
    }

    // MARK: - Attendance without the internet

    func test_attendanceRow_whenTheServerDoesNotAnswer_shouldComeFromTheLastAnswer() {
        XCTAssertEqual(hasAttendanceRow(cellsWithAttendanceTool(app: .teacher, isClass: true)), true)

        // WHEN the app starts again without the internet
        XCTAssertEqual(hasAttendanceRow(cellsWithAttendanceTool(app: .teacher, isClass: true, tools: nil)), true)

        // WHEN another person has logged in
        let defaults = environment.userDefaults
        environment.userDefaults = SessionDefaults(sessionID: "some other session")
        XCTAssertEqual(hasAttendanceRow(cellsWithAttendanceTool(app: .teacher, isClass: true, tools: nil)), false)
        environment.userDefaults = defaults

        // WHEN the server says that the class has no such tool any more
        XCTAssertEqual(hasAttendanceRow(cellsWithAttendanceTool(app: .teacher, isClass: true, tools: [])), false)
        XCTAssertEqual(hasAttendanceRow(cellsWithAttendanceTool(app: .teacher, isClass: true, tools: nil)), false)
    }

    func test_attendanceRow_whenTheServerHasNotAnsweredYet_shouldComeFromTheLastAnswer() {
        var rowsBefore: [CourseDetailsCellViewModel]?
        let toolsOfAnswers = [[Self.attendanceTool], [], [Self.makeAttendanceTool(id: "3")]]
        for tools in toolsOfAnswers {
            environment.userDefaults?.attendanceToolIDs = ["course_1": "2"]

            let rows = cellsWithAttendanceTool(app: .teacher, isClass: true, tools: tools, hasOtherTool: true) { rowsBefore = $0 }

            // WHEN the answer is on its way
            XCTAssertEqual(attendanceRows(rowsBefore), ["some attendance"])
            // THEN no row moves when it comes
            XCTAssertEqual(rows?.map(\.label), rowsBefore?.map(\.label))
            // WHEN it names the same tool, none, or another one
            switch tools.first?.id {
            case "2": XCTAssertEqual(attendanceRows(rows), ["some attendance"])
            case "3": XCTAssertEqual(attendanceRows(rows), ["other attendance"])
            default: XCTAssertEqual(attendanceRows(rows), [])
            }
            XCTAssertEqual(environment.userDefaults?.attendanceToolIDs["course_1"], tools.first?.id)
        }
    }

    func test_attendanceRow_whenThereIsNoLastAnswer_shouldWaitForTheServer() {
        var rowsBefore: [CourseDetailsCellViewModel]?

        let rows = cellsWithAttendanceTool(app: .teacher, isClass: true) { rowsBefore = $0 }

        XCTAssertEqual(rowsBefore?.contains { $0.label == "some attendance" }, false)
        XCTAssertEqual(attendanceRows(rows), ["some attendance"])
    }

    func test_markRow_shouldMarkTheAttendanceOnlyWhileItIsOpen() {
        let tab: Tab = databaseClient.insert()
        tab.save(.make(), in: databaseClient, context: .course("1"))
        let course = Course.save(.make(id: "1"), in: databaseClient)
        let testee = CourseDetailsViewModel(state: .data([
            SyllabusCellViewModel(tab: tab, course: course, selectedCallback: {}),
            AttendanceCellViewModel(tab: tab, course: course, attendanceToolID: "2", selectedCallback: {})
        ]))
        let page = UIViewController()
        let detail = UINavigationController(rootViewController: page)
        let before = testee.selectionViewModel.selectedIndex

        testee.markRow(openIn: detail)
        XCTAssertEqual(testee.selectionViewModel.selectedIndex, before)

        page.openedAddress = URL(string: "/courses/1/attendance/2")
        testee.markRow(openIn: detail)
        XCTAssertEqual(testee.selectionViewModel.selectedIndex, testee.showHome ? 2 : 1)
    }

    func test_markRow_whenTheSyllabusOfAClassIsOpen_shouldMarkIt() {
        let testee = makeLoadedViewModel(app: .teacher, defaultView: .syllabus, isClass: true, hasSyllabusTab: true)
        XCTAssertEqual(testee.selectionViewModel.selectedIndex, nil)

        testee.markRow(openIn: makeDetailWithSyllabus())

        XCTAssertEqual(testee.selectionViewModel.selectedIndex, 2)
    }

    func test_markRow_whenTheHomeRowOpensTheSyllabusToo_shouldLeaveTheMarkThere() {
        let testee = makeLoadedViewModel(app: .student, defaultView: .syllabus, hasSyllabusTab: true)
        XCTAssertEqual(testee.showHome, true)
        testee.selectionViewModel.cellTapped(at: 0)

        testee.markRow(openIn: makeDetailWithSyllabus())

        XCTAssertEqual(testee.selectionViewModel.selectedIndex, 0)
    }

    private func makeDetailWithSyllabus() -> UINavigationController {
        let page = UIViewController()
        page.openedAddress = URL(string: "/courses/1/syllabus")
        return UINavigationController(rootViewController: page)
    }

    private func attendanceRows(_ cells: [CourseDetailsCellViewModel]?) -> [String]? {
        cells?.filter { $0 is AttendanceCellViewModel }.map(\.label)
    }

    private func hasAttendanceRow(_ cells: [CourseDetailsCellViewModel]?) -> Bool {
        cells?.contains { $0 is AttendanceCellViewModel } == true
    }

    private static let attendanceTool = makeAttendanceTool(id: "2")

    private static func makeAttendanceTool(id: String) -> CourseNavigationTool {
        CourseNavigationTool(
            id: id,
            context_name: nil,
            context_id: nil,
            course_navigation: nil,
            name: "some name",
            url: URL(string: "https://RollCall.some.domain.com/launch")!
        )
    }

    private func toolsThatAreNear(isClass: Bool) -> [String?] {
        var tools: [String?] = []
        CourseDetailsViewModel.attendanceIsNear = { _, tool in tools.append(tool.id) }
        defer { CourseDetailsViewModel.attendanceIsNear = nil }
        _ = cellsWithAttendanceTool(app: .teacher, isClass: isClass)
        return tools
    }

    func test_state_whenStudentOpensClass_shouldHaveNoAttendanceRow() {
        let cells = cellsWithAttendanceTool(app: .student, isClass: true)

        XCTAssertEqual(cells?.contains { $0.label == "some attendance" }, false)
    }

    /// - parameters:
    ///   - tools: Nil if the server does not answer.
    private func cellsWithAttendanceTool(
        app: AppEnvironment.App,
        isClass: Bool,
        tools: [CourseNavigationTool]? = [CourseDetailsViewModelTests.attendanceTool],
        hasOtherTool: Bool = false,
        beforeTheAnswer: ([CourseDetailsCellViewModel]?) -> Void = { _ in }
    ) -> [CourseDetailsCellViewModel]? {
        AppEnvironment.shared.app = app
        api.mock(GetContextPermissions(context: .course("1"), permissions: [.useStudentView]), value: .make(use_student_view: true))
        api.mock(GetCourse(courseID: "1"), value: .make(default_view: .syllabus))
        let otherTool = APITab.make(
            id: ID("context_external_tool_3"),
            html_url: URL(string: "/3")!,
            label: "other attendance",
            type: .external,
            position: 4
        )
        api.mock(GetContextTabs(context: .course("1")), value: [
            .make(id: "people", label: "some people", position: 2),
            .make(id: ID("context_external_tool_2"), html_url: URL(string: "/2")!, label: "some attendance", type: .external, position: 3)
        ] + (hasOtherTool ? [otherTool] : []))
        api.mock(GetDashboardCards(), value: [
            .make(assetString: "course_1", courseCode: "some code", id: "1", isHomeroom: isClass)
        ])
        // The answer must come after the request, as from a real server. Else the page waits for it forever.
        let toolsRequest = api.mock(
            GetCourseNavigationToolsRequest(courseContextsCodes: ["course_1"]),
            value: tools,
            error: tools == nil ? URLError(.notConnectedToInternet) : nil
        )
        toolsRequest.suspend()

        let testee = CourseDetailsViewModel(context: .course("1"), offlineModeInteractor: mockOfflineModeInteractor)
        testee.viewDidAppear()
        drainMainQueue()
        beforeTheAnswer(rows(of: testee))
        toolsRequest.resume()
        drainMainQueue()
        return rows(of: testee)
    }

    private func rows(of testee: CourseDetailsViewModel) -> [CourseDetailsCellViewModel]? {
        guard case .data(let cells) = testee.state else { return nil }
        return cells
    }

    func test_homeroom_whenCourseIsClass_shouldHaveItsCoursesAndNoHomePage() {
        api.mock(GetCourse(courseID: "1"), value: .make(course_code: "some code"))
        api.mock(GetContextTabs(context: .course("1")), value: [.make()])
        api.mock(GetCourseNavigationToolsRequest(courseContextsCodes: ["course_1"]), value: [])
        api.mock(GetDashboardCards(), value: [
            .make(assetString: "course_1", courseCode: "some code", id: "1", isHomeroom: true),
            .make(assetString: "course_2", courseCode: "some code/some subject", id: "2"),
            .make(assetString: "course_3", courseCode: "another code/some subject", id: "3")
        ])
        AppEnvironment.shared.app = .student
        let testee = CourseDetailsViewModel(context: .course("1"), offlineModeInteractor: mockOfflineModeInteractor)

        testee.viewDidAppear()
        drainMainQueue()

        XCTAssertEqual(testee.isHomeroom, true)
        XCTAssertEqual(testee.homeroomCourses.map(\.id), ["2"])
        XCTAssertEqual(testee.showHome, false)
    }

    func test_state_whenCourseIsClass_shouldNameSyllabusAsImportantInfo() {
        api.mock(GetCourse(courseID: "1"), value: .make(course_code: "some code"))
        api.mock(GetContextTabs(context: .course("1")), value: [.make(id: "syllabus", label: "some label")])
        api.mock(GetContextPermissions(context: .course("1"), permissions: [.useStudentView]), value: .make(use_student_view: false))
        // The answer must come after the request, as from a real server. Else the page waits for it forever.
        let toolsRequest = api.mock(GetCourseNavigationToolsRequest(courseContextsCodes: ["course_1"]), value: [])
        toolsRequest.suspend()
        api.mock(GetDashboardCards(), value: [
            .make(assetString: "course_1", courseCode: "some code", id: "1", isHomeroom: true)
        ])
        AppEnvironment.shared.app = .student
        let testee = CourseDetailsViewModel(context: .course("1"), offlineModeInteractor: mockOfflineModeInteractor)

        testee.viewDidAppear()
        toolsRequest.resume()
        drainMainQueue()

        guard case .data(let cells) = testee.state else { return XCTFail("Unexpected state") }
        XCTAssertEqual(cells.map(\.label), ["Important Info"])
    }

    // MARK: - Prepared syllabus

    func test_preparedSyllabus_shouldBeThereOnlyWhileStudentSeesThePage() {
        // WHEN the page is on the screen
        let testee = makeLoadedViewModel(app: .student, defaultView: .syllabus)
        // THEN
        XCTAssertNotNil(PreparedSyllabusWebView.take())

        // WHEN student comes back to it
        testee.viewDidDisappear()
        testee.viewDidAppear()
        // THEN
        XCTAssertNotNil(PreparedSyllabusWebView.take())

        // WHEN another page is on the screen
        testee.viewDidDisappear()
        testee.viewDidAppear()
        testee.viewDidDisappear()
        // THEN
        XCTAssertNil(PreparedSyllabusWebView.take())
    }

    func test_preparedSyllabus_whenCourseHasNone_shouldNotBeThere() {
        let testee = makeLoadedViewModel(app: .student, defaultView: .modules)

        XCTAssertEqual(labels(of: testee), ["some people"])
        XCTAssertNil(PreparedSyllabusWebView.take())
    }

    // MARK: - Home

    func test_home_whenItIsModules_shouldBeTheOnlyModulesRow() {
        let testee = makeLoadedViewModel(app: .student, defaultView: .modules)

        XCTAssertEqual(testee.homeLabel, "some modules")
        XCTAssertEqual(testee.homeSubLabel, nil)
        XCTAssertEqual(testee.modulesHomeCell?.label, "some modules")
        XCTAssertEqual(testee.modulesHomeCell?.subtitle, nil)
        XCTAssertEqual(testee.modulesHomeCell?.iconImage, .moduleLine)
        XCTAssertEqual(labels(of: testee), ["some people"])

        // WHEN
        testee.modulesHomeCell?.selected(environment: environment, viewController: WeakViewController(UIViewController()))
        // THEN it opens the page that the home row opens
        XCTAssertEqual(router.lastRoutedTo(URL(string: "/courses/1/modules")!, withOptions: .detail), true)
        XCTAssertEqual(testee.homeRoute, URL(string: "/courses/1/modules"))
    }

    func test_home_whenItIsModulesButTheirRowIsHidden_shouldHaveTheirName() {
        let testee = makeLoadedViewModel(app: .student, defaultView: .modules, hasModulesTab: false)

        XCTAssertEqual(testee.homeLabel, "Modules")
        XCTAssertEqual(testee.modulesHomeCell?.label, "Modules")
        XCTAssertEqual(labels(of: testee), ["some people"])
    }

    func test_home_whenItIsNotModules_shouldKeepItsNameAndSecondLine() {
        let testee = makeLoadedViewModel(app: .student, defaultView: .syllabus)

        XCTAssertEqual(testee.homeLabel, "some home")
        XCTAssertEqual(testee.homeSubLabel, "Syllabus")
        XCTAssertNil(testee.modulesHomeCell)
        XCTAssertEqual(labels(of: testee), ["some people", "some modules"])
    }

    func test_modulesRow_whenTeacherOpensCourse() {
        // WHEN the course opens with its modules
        var testee = makeLoadedViewModel(app: .teacher, defaultView: .modules)
        // THEN
        XCTAssertEqual(labels(of: testee), ["some modules", "some people"])

        // WHEN it opens with another page
        testee = makeLoadedViewModel(app: .teacher, defaultView: .syllabus)
        // THEN
        XCTAssertEqual(labels(of: testee), ["some people", "some modules"])
    }

    func test_modulesRow_whenCourseIsClass_shouldStayInItsPlace() {
        let testee = makeLoadedViewModel(app: .student, defaultView: .modules, isClass: true)

        XCTAssertNil(testee.modulesHomeCell)
        XCTAssertEqual(testee.showHome, false)
        XCTAssertEqual(labels(of: testee), ["some people", "some modules"])
    }

    // MARK: - Saved rows

    func test_viewDidAppear_whenRowsAreSaved_shouldShowThemUntilNewAnswerComes() {
        _ = makeLoadedViewModel(app: .student, defaultView: .syllabus)
        let tabsRequest = api.mock(GetContextTabs(context: .course("1")), value: [
            .make(id: "people", html_url: URL(string: "/people")!, label: "some people", position: 2),
            .make(id: "pages", html_url: URL(string: "/pages")!, label: "some pages", position: 3)
        ])
        tabsRequest.suspend()
        let toolsRequest = api.mock(GetCourseNavigationToolsRequest(courseContextsCodes: ["course_1"]), value: [])
        toolsRequest.suspend()

        // WHEN the page opens again
        let testee = CourseDetailsViewModel(context: .course("1"), offlineModeInteractor: mockOfflineModeInteractor)
        testee.viewDidAppear()
        drainMainQueue()
        // THEN it asks the server and shows the saved rows
        XCTAssertEqual(tabsRequest.queue.count, 1)
        XCTAssertEqual(labels(of: testee), ["some people", "some modules"])

        // WHEN the answer comes
        tabsRequest.resume()
        toolsRequest.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(labels(of: testee), ["some people", "some pages"])
    }

    func test_viewDidAppear_whenRowsAreSavedAndRequestFails_shouldKeepRows() {
        _ = makeLoadedViewModel(app: .student, defaultView: .syllabus)
        api.mock(GetContextTabs(context: .course("1")), error: NSError.internalError())

        let testee = CourseDetailsViewModel(context: .course("1"), offlineModeInteractor: mockOfflineModeInteractor)
        testee.viewDidAppear()
        drainMainQueue()

        XCTAssertEqual(labels(of: testee), ["some people", "some modules"])
        XCTAssertEqual(testee.isNotUpdated, true)
    }

    func test_selection_whenNewRowsComeAboveIt_shouldStayOnItsRow() {
        let now = Date.make(year: 2025, month: 9, day: 15)
        Clock.mockNow(now)
        defer { Clock.reset() }
        let testee = makeLoadedViewModel(app: .student, defaultView: .syllabus)
        testee.selectionViewModel.cellTapped(at: 2)
        api.mock(GetContextTabs(context: .course("1")), value: [
            .make(id: "people", html_url: URL(string: "/people")!, label: "some people", position: 2),
            .make(id: "pages", html_url: URL(string: "/pages")!, label: "some pages", position: 3),
            .make(id: "modules", html_url: URL(string: "/modules")!, label: "some modules", position: 4)
        ])

        Clock.mockNow(now.addingTimeInterval(90))
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        drainMainQueue()

        XCTAssertEqual(labels(of: testee), ["some people", "some pages", "some modules"])
        XCTAssertEqual(testee.selectionViewModel.selectedIndex, 3)
    }

    func test_appReturnsToFront_shouldAskAgainWhenRowsAreOlderThanAMinute() {
        let now = Date.make(year: 2025, month: 9, day: 15)
        Clock.mockNow(now)
        defer { Clock.reset() }
        let testee = makeLoadedViewModel(app: .student, defaultView: .syllabus)
        let tabsRequest = api.mock(GetContextTabs(context: .course("1")), value: [])
        tabsRequest.suspend()

        // WHEN the rows are new
        Clock.mockNow(now.addingTimeInterval(30))
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        // THEN
        XCTAssertEqual(tabsRequest.queue.count, 0)

        // WHEN they are old, but another page is on the screen
        Clock.mockNow(now.addingTimeInterval(90))
        testee.viewDidDisappear()
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        // THEN
        XCTAssertEqual(tabsRequest.queue.count, 0)

        // WHEN the page comes back
        testee.viewDidAppear()
        drainMainQueue()
        // THEN
        XCTAssertEqual(tabsRequest.queue.count, 1)
        XCTAssertEqual(labels(of: testee), ["some people", "some modules"])
    }

    private func labels(of testee: CourseDetailsViewModel) -> [String]? {
        guard case .data(let cells) = testee.state else { return nil }
        return cells.map(\.label)
    }

    private func makeLoadedViewModel(
        app: AppEnvironment.App,
        defaultView: CourseDefaultView,
        hasModulesTab: Bool = true,
        isClass: Bool = false,
        hasSyllabusTab: Bool = false
    ) -> CourseDetailsViewModel {
        AppEnvironment.shared.app = app
        var tabs: [APITab] = [
            .make(id: "home", html_url: URL(string: "/home")!, label: "some home", position: 1),
            .make(id: "people", html_url: URL(string: "/people")!, label: "some people", position: 2)
        ]
        if hasModulesTab {
            tabs.append(.make(id: "modules", html_url: URL(string: "/modules")!, label: "some modules", position: 3))
        }
        if hasSyllabusTab {
            tabs.append(.make(id: "syllabus", html_url: URL(string: "/syllabus")!, label: "some syllabus", position: 4))
        }
        api.mock(GetCourse(courseID: "1"), value: .make(default_view: defaultView))
        api.mock(GetContextTabs(context: .course("1")), value: tabs)
        api.mock(GetContextPermissions(context: .course("1"), permissions: [.useStudentView]), value: .make(use_student_view: false))
        api.mock(GetDashboardCards(), value: [
            .make(assetString: "course_1", courseCode: "some code", id: "1", isHomeroom: isClass)
        ])
        // The answer must come after the request, as from a real server. Else the page waits for it forever.
        let toolsRequest = api.mock(GetCourseNavigationToolsRequest(courseContextsCodes: ["course_1"]), value: [])
        toolsRequest.suspend()

        let testee = CourseDetailsViewModel(context: .course("1"), offlineModeInteractor: mockOfflineModeInteractor)
        testee.viewDidAppear()
        toolsRequest.resume()
        drainMainQueue()
        return testee
    }

    func testTeacherProperties() {
        api.mock(GetCourse(courseID: "1"), value: .make(default_view: .syllabus))
        api.mock(GetContextTabs(context: .course("1")), value: [.make()])
        api.mock(GetContextPermissions(context: .course("1"), permissions: [.useStudentView]), value: .make(use_student_view: true))
        api.mock(GetCustomColors(), value: APICustomColors(custom_colors: ["course_1": "#FF0000"]))
        api.mock(GetCourseNavigationToolsRequest(courseContextsCodes: ["course_1"]), value: [])

        AppEnvironment.shared.app = .teacher
        let testee = CourseDetailsViewModel(context: .course("1"), offlineModeInteractor: mockOfflineModeInteractor)
        XCTAssertEqual(testee.state, .loading)
        testee.viewDidAppear()

        XCTAssertEqual(testee.courseColor.hexString, UIColor(hexString: "#FF0000")!.ensureContrast(against: .backgroundLightest).hexString)
        XCTAssertEqual(testee.homeLabel, nil)
        XCTAssertEqual(testee.homeSubLabel, nil)
        XCTAssertEqual(testee.homeRoute, URL(string: "/empty?contextColor=ed0000")!)

        XCTAssertFalse(testee.showHome)
        XCTAssertTrue(testee.showSettings)
        XCTAssertTrue(testee.showStudentView)
        XCTAssertEqual(testee.courseName, "Course One")
        XCTAssertEqual(testee.navigationBarTitle, "C1")
        XCTAssertEqual(testee.settingsRoute, URL(string: "courses/1/settings")!)
        XCTAssertEqual(testee.courseID, "1")
    }

    func testStudentProperties() {
        api.mock(GetCourse(courseID: "1"), value: .make(default_view: .syllabus))
        api.mock(GetContextTabs(context: .course("1")), value: [.make()])
        api.mock(GetContextPermissions(context: .course("1"), permissions: [.useStudentView]), value: .make(use_student_view: true))
        api.mock(GetCustomColors(), value: APICustomColors(custom_colors: ["course_1": "#FF0000"]))
        api.mock(GetCourseNavigationToolsRequest(courseContextsCodes: ["course_1"]), value: [])

        AppEnvironment.shared.app = .student
        let testee = CourseDetailsViewModel(context: .course("1"), offlineModeInteractor: mockOfflineModeInteractor)
        XCTAssertEqual(testee.state, .loading)
        testee.viewDidAppear()
        drainMainQueue()

        XCTAssertEqual(testee.courseColor.hexString, UIColor(hexString: "#FF0000")!.ensureContrast(against: .backgroundLightest).hexString)
        XCTAssertEqual(testee.homeLabel, "Home")
        XCTAssertEqual(testee.homeSubLabel, "Syllabus")
        XCTAssertEqual(testee.homeRoute, URL(string: "/courses/1/syllabus")!)

        XCTAssertTrue(testee.showHome)
        XCTAssertFalse(testee.showSettings)
        XCTAssertFalse(testee.showStudentView)
        XCTAssertEqual(testee.courseName, "Course One")
        XCTAssertEqual(testee.navigationBarTitle, "C1")
        XCTAssertEqual(testee.settingsRoute, URL(string: "courses/1/settings")!)
        XCTAssertEqual(testee.courseID, "1")
    }
}
