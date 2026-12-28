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
import XCTest

final class ConfirmationTests: XCTestCase {

    func test_notifyCompletion_whenTheActionAsksAgainAtOnce_shouldKeepTheNewQuestion() {
        let testee = ConfirmationViewModel(title: "", cancelButtonTitle: "", confirmButtons: [.init(title: "", option: 42)])
        var answers: [String] = []
        var subscriptions = Set<AnyCancellable>()
        testee.userConfirmation()
            .sink {
                answers.append("first")
                testee.userConfirmation()
                    .sink { answers.append("second") }
                    .store(in: &subscriptions)
            }
            .store(in: &subscriptions)

        testee.notifyCompletion(option: 42)
        XCTAssertEqual(answers, ["first"])

        testee.notifyCompletion(option: 42)
        XCTAssertEqual(answers, ["first", "second"])
    }
}
