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
@testable import Student
import TestsFoundation
import XCTest

final class QuestionToChangeAccountTests: StudentTestCase {

    func test_question_shouldSayWhatIsLost() throws {
        let cases: [(loss: UnsentPages.Loss, message: String, button: String)] = [
            (.nothing, "Do you want to change to some name?", "Change account"),
            (.recording, "Do you want to change to some name? The recording is not saved.", "Change account"),
            (.unknown, "Do you want to change to some name? Anything that you have not sent or saved is lost.", "Change account"),
            (
                .discussion,
                "Do you want to change to some name? Your answer in the discussion is not sent and can be lost if you change.",
                "Change Anyway"
            )
        ]
        for item in cases {
            var changeCount = 0

            let testee = StudentAppDelegate.questionToChangeAccount(to: .make(userName: "some name"), losing: item.loss) { changeCount += 1 }

            XCTAssertEqual(testee.message, item.message)
            XCTAssertEqual(testee.actions.map(\.title), ["Cancel", item.button])
            let change = try XCTUnwrap(testee.actions.last as? AlertAction)
            change.handler?(change)
            XCTAssertEqual(changeCount, 1)
        }
    }
}
