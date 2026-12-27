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
import Foundation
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

    private var wasAutomationOn = false

    override func setUp() {
        super.setUp()
        wasAutomationOn = setAutomation(true)
    }

    override func tearDown() {
        _ = setAutomation(wasAutomationOn)
        super.tearDown()
    }

    /// In the drawer at its full height, a screen reader found neither the points nor the matrix.
    func test_drawer_atEachHeight_shouldGiveTheMatrixToVoiceOver() throws {
        let halfOpen = labels(drawerState: .mid)
        // The system makes these elements only for a screen reader or for automation. Without them this test can say nothing.
        try XCTSkipIf(halfOpen.isEmpty, "No elements for a screen reader")
        XCTAssertEqual(has(testData.criterionName, in: halfOpen), true, "\(halfOpen)")
        XCTAssertEqual(has(testData.studentName, in: halfOpen), true, "\(halfOpen)")
        XCTAssertEqual(has("Attempt 1", in: halfOpen), true, "\(halfOpen)")

        let fullyOpen = labels(drawerState: .max)
        XCTAssertEqual(has(testData.criterionName, in: fullyOpen), true, "\(fullyOpen)")
        XCTAssertEqual(has("Comments", in: fullyOpen), true, "\(fullyOpen)")
        XCTAssertEqual(has("Close drawer", in: fullyOpen), true, "\(fullyOpen)")
        // The drawer covers them. A tool for UI tests still lists what is hidden from a screen reader, so only this test can tell.
        XCTAssertEqual(has(testData.studentName, in: fullyOpen), false, "\(fullyOpen)")
        XCTAssertEqual(has("Attempt 1", in: fullyOpen), false, "\(fullyOpen)")
    }

    /// The drawer covers the line of the student, and the mark for a failed save stands there.
    func test_drawer_atItsFullHeight_shouldSayThatTheResultIsNotSaved() throws {
        let request = PutSubmissionGradeRequest(courseID: "1", assignmentID: "7", userID: "3")
        api.mock(withData: request) { _ in (nil, nil, NSError.internalError()) }

        let before = labels(drawerState: .max)
        try XCTSkipIf(before.isEmpty, "No elements for a screen reader")
        XCTAssertEqual(has("could not be saved", in: before), false, "\(before)")

        let after = labels(drawerState: .max) { [self] page in
            page.gradeViewModel.setPointsGrade(7)
            waitUntil(5, shouldFail: true) { page.gradeSavingStatePublisher.value == .failure }
        }
        XCTAssertEqual(has("“\(String.format(pts: 7))” could not be saved.", in: after), true, "\(after)")
        XCTAssertEqual(has("Retry", in: after), true, "\(after)")
        // The field for the points is still there.
        XCTAssertEqual(has("Grade", in: after), true, "\(after)")
    }

    // MARK: - Private helpers

    /// Without a screen reader, SwiftUI makes no elements for one. This switch of the system is the one that UI tests turn on.
    /// - returns: What it was before.
    private func setAutomation(_ isOn: Bool) -> Bool {
        let path = "/usr/lib/libAccessibility.dylib"
        let simulatorRoot = ProcessInfo.processInfo.environment["IPHONE_SIMULATOR_ROOT"] ?? ""
        guard let library = dlopen(path, RTLD_NOW) ?? dlopen(simulatorRoot + path, RTLD_NOW),
              let getter = dlsym(library, "_AXSAutomationEnabled"),
              let setter = dlsym(library, "_AXSSetAutomationEnabled")
        else { return false }
        let wasOn = unsafeBitCast(getter, to: (@convention(c) () -> Int32).self)() != 0
        unsafeBitCast(setter, to: (@convention(c) (Int32) -> Void).self)(isOn ? 1 : 0)
        return wasOn
    }

    private func has(_ text: String, in labels: [String]) -> Bool {
        labels.contains { $0.contains(text) }
    }

    private func labels(drawerState: DrawerState, prepare: (SpeedGraderPageViewModel) -> Void = { _ in }) -> [String] {
        let assignment = Assignment.make(
            from: .make(id: "7", rubric: [.make(description: testData.criterionName, id: "c1")]),
            in: databaseClient
        )
        let submission = Submission.make(
            from: .make(assignment_id: "7", attempt: 1, user: .make(id: "3", name: testData.studentName, short_name: testData.studentName), user_id: "3"),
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
        prepare(viewModel)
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
