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

import Combine
import SwiftUI
import TestsFoundation
import XCTest
@testable import Core
@testable import Teacher

final class SpeedGraderPageViewTests: TeacherTestCase {

    private static let testData = (
        studentName: "some student",
        criterionName: "some criterion"
    )
    private lazy var testData = Self.testData

    /// In the drawer at its full height, a screen reader found neither the points nor the matrix.
    func test_drawer_atEachHeight_shouldGiveTheMatrixToVoiceOver() throws {
        let halfOpen = labels(drawerState: .mid)
        // The system makes these elements only on some machines when no screen reader runs. Then this test can say nothing.
        try XCTSkipIf(halfOpen.isEmpty, "No elements for a screen reader")
        XCTAssertEqual(has(testData.criterionName, in: halfOpen), true)
        XCTAssertEqual(has(testData.studentName, in: halfOpen), true)

        let fullyOpen = labels(drawerState: .max)
        XCTAssertEqual(has(testData.criterionName, in: fullyOpen), true)
        XCTAssertEqual(has("Comments", in: fullyOpen), true)
        XCTAssertEqual(has("Close drawer", in: fullyOpen), true)
        // The drawer covers it.
        XCTAssertEqual(has(testData.studentName, in: fullyOpen), false)
    }

    // MARK: - Private helpers

    private func has(_ text: String, in labels: [String]) -> Bool {
        labels.contains { $0.contains(text) }
    }

    private func labels(drawerState: DrawerState) -> [String] {
        let assignment = Assignment.make(
            from: .make(id: "7", rubric: [.make(description: testData.criterionName, id: "c1")]),
            in: databaseClient
        )
        let submission = Submission.make(
            from: .make(assignment_id: "7", user: .make(id: "3", name: testData.studentName, short_name: testData.studentName), user_id: "3"),
            in: databaseClient
        )
        let viewModel = SpeedGraderAssembly.makePageViewModel(
            context: .course("1"),
            assignment: assignment,
            submission: submission,
            gradingScheme: nil,
            contextColor: Publishers.typedEmpty(),
            gradeStatusInteractor: GradeStatusInteractorMock(),
            submissionWordCountInteractor: SubmissionWordCountInteractorMock(),
            customGradebookColumnsInteractor: CustomGradebookColumnsInteractorMock(),
            shownUserID: Publishers.typedEmpty(),
            env: environment
        )
        let page = hostSwiftUIController(SpeedGraderPageView(
            userIndexInSubmissionList: 0,
            viewModel: viewModel,
            landscapeSplitLayoutViewModel: .init(),
            drawerState: drawerState,
            handleRefresh: nil
        ))
        drainMainQueue()
        page.view.layoutIfNeeded()
        return labels(in: page.view)
    }

    /// As a screen reader goes through the page: of neighbours it takes only the modal one, if there is one.
    private func labels(in element: NSObject) -> [String] {
        if element.accessibilityElementsHidden || (element as? UIView)?.isHidden == true { return [] }
        if element.isAccessibilityElement {
            return [element.accessibilityLabel, element.accessibilityValue].compactMap { $0 }
        }
        var children = element.accessibilityElements as? [NSObject] ?? []
        if children.isEmpty { children = (element as? UIView)?.subviews ?? [] }
        if let modal = children.last(where: \.accessibilityViewIsModal) { children = [modal] }
        return children.flatMap(labels(in:))
    }
}
