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

    func testTabCells() {
        AppEnvironment.shared.app = .teacher
        api.mock(GetContextPermissions(context: .course("1"), permissions: [.useStudentView]),
                 value: .make(use_student_view: true))
        api.mock(GetCourse(courseID: "1"),
                 value: .make(default_view: .syllabus))
        api.mock(GetContextTabs(context: .course("1")),
                 value: [
                    .make(id: ID("context_external_tool_2"),
                          html_url: URL(string: "/2")!,
                          label: "attendance",
                          type: .external)
                 ])
        let toolsRequest = api.mock(GetCourseNavigationToolsRequest(courseContextsCodes: ["course_1"]),
                                    value: [
                                        .init(id: "2",
                                              context_name: "course_1",
                                              context_id: "course_1",
                                              course_navigation: nil,
                                              name: "attendance",
                                              url: URL(string: "rollcall.some.domain.com")!)
                                    ])
        toolsRequest.suspend()

        let testee = CourseDetailsViewModel(context: .course("1"), offlineModeInteractor: mockOfflineModeInteractor)
        testee.viewDidAppear()
        toolsRequest.resume()

        guard case .data(let cellViewModels) = testee.state else {
            return XCTFail("Unexpected state")
        }

        guard cellViewModels.count == 2 else {
            return XCTFail("Invalid cell count \(cellViewModels.count)")
        }

        XCTAssertEqual(cellViewModels[0].label, "attendance")
        XCTAssertEqual(cellViewModels[1].label, "Student View")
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

    func test_state_whenHomeIsModules_shouldHaveNoSecondModulesRow() {
        api.mock(GetCourse(courseID: "1"), value: .make(default_view: .modules))
        api.mock(GetContextTabs(context: .course("1")), value: [
            .make(id: "home", html_url: URL(string: "/home")!, label: "some home"),
            .make(id: "modules", html_url: URL(string: "/modules")!, label: "some modules"),
            .make(id: "people", html_url: URL(string: "/people")!, label: "some people")
        ])
        api.mock(GetContextPermissions(context: .course("1"), permissions: [.useStudentView]), value: .make(use_student_view: false))
        // The answer must come after the request, as from a real server. Else the page waits for it forever.
        let toolsRequest = api.mock(GetCourseNavigationToolsRequest(courseContextsCodes: ["course_1"]), value: [])
        toolsRequest.suspend()
        AppEnvironment.shared.app = .student
        let testee = CourseDetailsViewModel(context: .course("1"), offlineModeInteractor: mockOfflineModeInteractor)

        testee.viewDidAppear()
        toolsRequest.resume()
        drainMainQueue()

        guard case .data(let cells) = testee.state else { return XCTFail("Unexpected state") }
        XCTAssertEqual(testee.homeLabel, "some home")
        XCTAssertEqual(cells.map(\.label), ["some people"])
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
        XCTAssertEqual(testee.homeLabel, nil)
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
