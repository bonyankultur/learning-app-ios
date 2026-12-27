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
@testable import Core
import Foundation
import SwiftUI
@testable import Teacher
import TestsFoundation
import XCTest

/// With a real field that gets and loses the focus.
final class GradeInputTextFieldCellTests: TeacherTestCase {

    private final class Model: ObservableObject {
        @Published var savedText = "2.33"
        @Published var otherChoiceCount = 0
        @Published var isFieldShown = true
        @Published var width: CGFloat = 400
        var sent: [String] = []
        var endedWithoutChange: [String] = []
    }

    private struct Page: View {
        @ObservedObject var model: Model

        var body: some View {
            if model.isFieldShown {
                cell
                    .frame(width: model.width)
                    .environment(\.dynamicTypeSize, .accessibility5)
            }
        }

        private var cell: some View {
            GradeInputTextFieldCell(
                title: "some title",
                subtitle: nil,
                placeholder: "some placeholder",
                suffix: nil,
                text: Binding(get: { model.savedText }, set: { model.sent.append($0) }),
                isSaving: .init(false),
                otherChoiceCount: { model.otherChoiceCount },
                onEndWithoutChange: { model.endedWithoutChange.append($0) }
            )
        }
    }

    private var model: Model!
    private var field: UITextField!
    private var page: UIViewController!

    override func setUp() {
        super.setUp()
        model = Model()
        page = hostSwiftUIController(Page(model: model))
        page.view.layoutIfNeeded()
        drainMainQueue()
        field = findField(in: page.view)
    }

    override func tearDown() {
        model = nil
        field = nil
        page = nil
        super.tearDown()
    }

    func test_isSuffixBelow_shouldBeOnlyIfTheNumberHasTooLittleRoom() {
        let layout = GradeFieldLayout(minFieldWidth: 100)

        XCTAssertEqual(layout.isSuffixBelow(width: 300, suffixWidth: 192), false)
        XCTAssertEqual(layout.isSuffixBelow(width: 300, suffixWidth: 193), true)
        // The question is how wide it wants to be.
        XCTAssertEqual(layout.isSuffixBelow(width: nil, suffixWidth: 500), false)
    }

    func test_field_whenNothingIsTyped_shouldSendNothing() {
        enter()
        leave()

        XCTAssertEqual(model.sent, [])
        XCTAssertEqual(model.endedWithoutChange, ["2.33"])
    }

    func test_field_whenANumberIsTyped_shouldSendItOnce() {
        enter()
        type("5")
        leave()

        XCTAssertEqual(model.sent, ["5"])
        XCTAssertEqual(model.endedWithoutChange, [])
    }

    func test_field_whenItIsCleared_shouldSendTheEmptyText() {
        enter()
        type("")
        leave()

        XCTAssertEqual(model.sent, [""])
    }

    func test_field_whenTheServerHasANewValueWhileTheTeacherTypes_shouldSendTheTypedText() {
        enter()
        type("5")

        model.savedText = "7"
        drainMainQueue()
        leave()

        XCTAssertEqual(model.sent, ["5"])
    }

    func test_field_whenTheTeacherMakesAnotherChoice_shouldNotSendTheTypedText() {
        enter()
        type("5")

        model.otherChoiceCount += 1
        drainMainQueue()
        leave()

        XCTAssertEqual(model.sent, [])
    }

    // MARK: - The field goes away while the teacher types

    func test_field_whenItGoesAway_shouldSendTheTypedTextOnceAndNotStandStill() {
        enter()
        type("5")

        let seconds = secondsOf { model.isFieldShown = false }

        XCTAssertNil(findField(in: page.view))
        XCTAssertEqual(model.sent, ["5"])
        XCTAssertLessThan(seconds, 1)
    }

    func test_field_whenItGoesAwayWithAnotherChoice_shouldNotSendTheTypedText() {
        enter()
        type("0.7")

        // WHEN the teacher taps a step, and the criterion becomes one row
        model.otherChoiceCount += 1
        model.isFieldShown = false
        drainMainQueue()

        // THEN
        XCTAssertNil(findField(in: page.view))
        XCTAssertEqual(model.sent, [])
    }

    func test_field_whenANumberIsTypedAfterAnotherChoice_shouldSendIt() {
        enter()
        type("5")
        model.otherChoiceCount += 1
        drainMainQueue()

        type("7")
        leave()

        XCTAssertEqual(model.sent, ["7"])
    }

    /// The cell stays, and only the field in it is another one: beside the title, or under it.
    func test_field_whenTheLayoutChanges_shouldSendTheTypedTextOnceAndNotStandStill() throws {
        // Both must surely differ: all fits beside the title in the first width, and nothing in the second one.
        model.width = 2000
        drainMainQueue()
        page.view.layoutIfNeeded()
        drainMainQueue()
        field = try XCTUnwrap(findField(in: page.view))
        enter()
        type("5")

        let seconds = secondsOf { model.width = 60 }

        XCTAssertEqual(findField(in: page.view) === field, false, "The layout has not changed, so this test says nothing")
        XCTAssertEqual(model.sent, ["5"])
        XCTAssertLessThan(seconds, 1)
    }

    func test_field_whenThePageCloses_shouldSendTheTypedTextOnce() {
        enter()
        type("5")

        window.rootViewController = UIViewController()
        page = nil
        field = nil
        drainMainQueue()

        XCTAssertEqual(model.sent, ["5"])
    }

    // MARK: - Private helpers

    private func secondsOf(_ change: () -> Void) -> TimeInterval {
        let start = ProcessInfo.processInfo.systemUptime
        change()
        drainMainQueue()
        page.view.layoutIfNeeded()
        drainMainQueue()
        return ProcessInfo.processInfo.systemUptime - start
    }

    private func enter() {
        XCTAssertEqual(field.becomeFirstResponder(), true)
        drainMainQueue()
    }

    private func leave() {
        field.resignFirstResponder()
        drainMainQueue()
    }

    private func type(_ text: String) {
        field.selectAll(nil)
        if text.isEmpty { field.deleteBackward() } else { field.insertText(text) }
        drainMainQueue()
    }

    private func findField(in view: UIView) -> UITextField? {
        if let field = view as? UITextField { return field }
        for subview in view.subviews {
            if let field = findField(in: subview) { return field }
        }
        return nil
    }
}
