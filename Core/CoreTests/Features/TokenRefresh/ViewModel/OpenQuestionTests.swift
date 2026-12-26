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
import XCTest

final class OpenQuestionTests: XCTestCase {

    private var goneCount = 0
    private var answerCount = 0

    func test_whenGone_whenTheAlertGoesAwayWithoutATap_shouldBeCalledOnce() {
        var alert: UIAlertController? = makeAlert()
        XCTAssertEqual(alert?.actions.count, 2)

        alert = nil

        waitUntil(5, shouldFail: true) { goneCount > 0 }
        XCTAssertEqual(goneCount, 1)
        XCTAssertEqual(answerCount, 0)
    }

    func test_whenGone_whenThePersonHasAnswered_shouldNotBeCalled() throws {
        var alert: UIAlertController? = makeAlert()
        let action = try XCTUnwrap(alert?.actions.first as? AlertAction)
        action.handler?(action)

        alert = nil

        waitUntil(1) { goneCount > 0 }
        XCTAssertEqual(goneCount, 0)
        XCTAssertEqual(answerCount, 1)
    }

    // MARK: - Private helpers

    private func makeAlert() -> UIAlertController {
        let question = OpenQuestion { self.goneCount += 1 }
        let alert = UIAlertController(title: nil, message: "some text", preferredStyle: .alert)
        alert.addAction(AlertAction("some title", handler: question.answered { self.answerCount += 1 }))
        alert.addAction(AlertAction("other title", handler: question.answered { self.answerCount += 1 }))
        return alert
    }
}
