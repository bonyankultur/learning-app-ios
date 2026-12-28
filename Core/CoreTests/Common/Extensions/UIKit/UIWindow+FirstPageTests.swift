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

final class UIWindowFirstPageTests: XCTestCase {

    func test_showFirstPage_shouldShowThePageAndTellTheEnd() {
        for reducesMotion in [true, false] {
            let window = UIWindow.inTestScene()
            window.rootViewController = UIViewController()
            window.isHidden = false
            let page = UIViewController()
            var endCount = 0

            window.showFirstPage(page, reducesMotion: reducesMotion) { endCount += 1 }

            XCTAssertEqual(window.rootViewController, page)
            waitUntil(5, shouldFail: true) { endCount == 1 }
            window.isHidden = true
        }
    }
}
