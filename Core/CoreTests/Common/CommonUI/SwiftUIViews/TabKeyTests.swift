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

final class NextTextFieldTests: CoreTestCase {

    private var page: UIView!
    private var points1: UITextField!
    private var note1: UITextView!
    private var points2: UITextField!
    private var note2: UITextView!

    override func setUp() {
        super.setUp()
        page = window.rootViewController?.view
        let list = UIScrollView(frame: page.bounds)
        page.addSubview(list)
        points1 = add(.init(), x: 0, y: 100, to: list)
        // Two fields beside each other seldom have the same height.
        note1 = add(.init(), x: 120, y: 104, to: list)
        points2 = add(.init(), x: 0, y: 300, to: list)
        note2 = add(.init(), x: 120, y: 304, to: list)
    }

    override func tearDown() {
        page.subviews.last?.removeFromSuperview()
        page = nil
        points1 = nil
        note1 = nil
        points2 = nil
        note2 = nil
        super.tearDown()
    }

    func test_move_shouldGoThroughTheFieldsAsTheyStandAndRound() {
        points1.becomeFirstResponder()
        XCTAssertEqual(fields(isForward: true), [note1, points2, note2, points1])
        XCTAssertEqual(fields(isForward: false), [note2, points2, note1, points1])
    }

    func test_move_shouldLeaveOutWhatThePersonCannotWriteIn() {
        points2.isEnabled = false
        let folded = UIView(frame: CGRect(x: 0, y: 200, width: 300, height: 0))
        folded.clipsToBounds = true
        points1.superview?.addSubview(folded)
        _ = add(UITextField(), x: 0, y: 0, to: folded)
        let beside = add(UITextField(), x: 200, y: 150, to: page)

        note1.becomeFirstResponder()
        NextTextField.move(isForward: true, in: page)
        XCTAssertEqual(note2.isFirstResponder, true)
        beside.removeFromSuperview()
    }

    func test_move_whenNoFieldIsActive_shouldDoNothing() {
        NextTextField.move(isForward: true, in: page)

        XCTAssertEqual([points1, note1, points2, note2].contains { $0.isFirstResponder }, false)
    }

    // MARK: - Private helpers

    private func add<Field: UIView>(_ field: Field, x: CGFloat, y: CGFloat, to view: UIView) -> Field {
        field.frame = CGRect(x: x, y: y, width: 100, height: 30)
        view.addSubview(field)
        return field
    }

    /// Where the caret stands after each of four steps.
    private func fields(isForward: Bool) -> [UIView?] {
        let all: [UIView] = [points1, note1, points2, note2]
        return (0..<4).map { _ in
            NextTextField.move(isForward: isForward, in: page)
            return all.first { $0.isFirstResponder }
        }
    }
}
