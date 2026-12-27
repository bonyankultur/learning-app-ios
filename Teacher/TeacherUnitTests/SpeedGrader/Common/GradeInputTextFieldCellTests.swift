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
import SwiftUI
@testable import Teacher
import TestsFoundation
import XCTest

/// With a real field that gets and loses the focus.
final class GradeInputTextFieldCellTests: TeacherTestCase {

    private final class Model: ObservableObject {
        @Published var savedText = "2.33"
        @Published var otherChoiceCount = 0
        var sent: [String] = []
        var endedWithoutChange: [String] = []
    }

    private struct Page: View {
        @ObservedObject var model: Model

        var body: some View {
            GradeInputTextFieldCell(
                title: "some title",
                subtitle: nil,
                placeholder: "some placeholder",
                suffix: nil,
                text: Binding(get: { model.savedText }, set: { model.sent.append($0) }),
                isSaving: .init(false),
                otherChoiceCount: model.otherChoiceCount,
                onEndWithoutChange: { model.endedWithoutChange.append($0) }
            )
        }
    }

    private var model: Model!
    private var field: UITextField!

    override func setUp() {
        super.setUp()
        model = Model()
        let page = hostSwiftUIController(Page(model: model))
        page.view.layoutIfNeeded()
        drainMainQueue()
        field = findField(in: page.view)
    }

    override func tearDown() {
        model = nil
        field = nil
        super.tearDown()
    }

    func test_field_whenNothingIsTyped_shouldSendNothing() {
        enter()
        leave()

        XCTAssertEqual(model.sent, [])
        XCTAssertEqual(model.endedWithoutChange, ["2.33"])
    }

    func test_field_whenANumberIsTyped_shouldSendItBeforeAnythingElseHappens() {
        enter()
        type("5")

        field.resignFirstResponder()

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

    // MARK: - Private helpers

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
