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

@testable import Core
import TestsFoundation
import UIKit
import XCTest

final class CourseDetailsViewTests: CoreTestCase {

    private static let now = Date.make(year: 2025, month: 9, day: 15)

    override func setUp() {
        super.setUp()
        Clock.mockNow(Self.now)
    }

    override func tearDown() {
        Clock.reset()
        super.tearDown()
    }

    /// The server mostly answers with the rows that are on the screen already, and the mark goes to the new ones. If they count as equal to the
    /// old ones, SwiftUI can leave the old ones on the screen. It does that only in the app as it is published, and not in this build for tests.
    /// So the picture alone does not show the fault, and the test also compares the rows.
    func test_mark_whenTheServerHasAnsweredWithTheSameRows_shouldBeOnTheScreen() throws {
        let viewModel = makeViewModel()
        let page = CoreHostingController(CourseDetailsView(viewModel: viewModel))
        window.rootViewController = page
        waitUntil(5, shouldFail: true) { rows(of: viewModel).count == 2 }
        drainMainQueue()
        let oldRow = try XCTUnwrap(rows(of: viewModel).first)
        let oldState = viewModel.state

        // WHEN the same rows come again
        Clock.mockNow(Self.now.addingTimeInterval(90))
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        waitUntil(5, shouldFail: true) { rows(of: viewModel).first !== oldRow }
        XCTAssertEqual(rows(of: viewModel).first?.tabID, oldRow.tabID)
        XCTAssertNotEqual(viewModel.state, oldState)
        let unmarked = makePicture(of: page)
        XCTAssertEqual(makePicture(of: page), unmarked)
        // AND the person chooses one
        viewModel.selectionViewModel.cellTapped(at: 0)
        // THEN
        XCTAssertEqual(rows(of: viewModel).map(\.isHighlighted), [true, false])
        XCTAssertNotEqual(makePicture(of: page), unmarked)
    }

    // MARK: - Private helpers

    private func makeViewModel() -> CourseDetailsViewModel {
        environment.app = .teacher
        api.mock(GetCourse(courseID: "1"), value: .make())
        api.mock(GetContextTabs(context: .course("1")), value: [
            .make(id: "people", html_url: URL(string: "/people")!, label: "some people", position: 2),
            .make(id: "syllabus", html_url: URL(string: "/syllabus")!, label: "some info", position: 3)
        ])
        api.mock(GetContextPermissions(context: .course("1"), permissions: [.useStudentView]), value: .make(use_student_view: false))
        api.mock(GetCourseNavigationToolsRequest(courseContextsCodes: ["course_1"]), value: [])
        api.mock(GetDashboardCards(), value: [.make(assetString: "course_1", id: "1", isHomeroom: true)])
        let offlineMode = OfflineModeInteractorMock()
        offlineMode.mockIsInOfflineMode.accept(false)
        return CourseDetailsViewModel(context: .course("1"), offlineModeInteractor: offlineMode)
    }

    private func rows(of viewModel: CourseDetailsViewModel) -> [CourseDetailsCellViewModel] {
        guard case .data(let rows) = viewModel.state else { return [] }
        return rows
    }

    private func makePicture(of page: UIViewController) -> Data {
        drainMainQueue()
        return UIGraphicsImageRenderer(bounds: page.view.bounds).pngData { _ in
            page.view.drawHierarchy(in: page.view.bounds, afterScreenUpdates: true)
        }
    }
}
