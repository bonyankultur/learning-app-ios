//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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

import XCTest
@testable import Core
import SwiftUI

class CoreHostingControllerTests: CoreTestCase {
    func testNavigationBarStyle() throws {
        let controller = hostSwiftUIController(
            Text(verbatim: "SwiftUI!")
                .navigationBarStyle(.color(.red))
        )
        controller.viewWillAppear(false)

        if #unavailable(iOS 26) {
            XCTAssertEqual(controller.navigationBarStyle, .color(.red))
        }
    }

    // MARK: - Room for the keyboard

    func test_startWithoutRoomForKeyboard_shouldGiveRoomFromTheNextKeyboardOn() {
        let testee = CoreHostingController(Text(verbatim: "some text"))
        XCTAssertEqual(testee.safeAreaRegions, .all)

        // WHEN an earlier keyboard has gone
        post(UIResponder.keyboardWillShowNotification)
        post(UIResponder.keyboardDidHideNotification)
        testee.startWithoutRoomForKeyboard()
        // THEN
        XCTAssertEqual(testee.safeAreaRegions, .container)

        // WHEN the next one comes
        post(UIResponder.keyboardWillShowNotification)
        // THEN
        XCTAssertEqual(testee.safeAreaRegions, .all)
    }

    func test_startWithoutRoomForKeyboard_whenTheKeyboardOfThePageBeforeIsStillThere() {
        // WHEN it goes with that page
        post(UIResponder.keyboardWillShowNotification)
        var testee = CoreHostingController(Text(verbatim: "some text"))
        testee.startWithoutRoomForKeyboard()
        XCTAssertEqual(testee.safeAreaRegions, .container)
        post(UIResponder.keyboardWillHideNotification)
        testee.viewDidAppear(false)
        // THEN
        XCTAssertEqual(testee.safeAreaRegions, .container)

        // WHEN it stays
        post(UIResponder.keyboardWillShowNotification)
        testee = CoreHostingController(Text(verbatim: "some text"))
        testee.startWithoutRoomForKeyboard()
        testee.viewDidAppear(false)
        // THEN
        XCTAssertEqual(testee.safeAreaRegions, .all)
    }

    // MARK: - Private helpers

    private func post(_ name: Notification.Name) {
        // The state lives as long as the app.
        addTeardownBlock { NotificationCenter.default.post(name: UIResponder.keyboardDidHideNotification, object: nil) }
        NotificationCenter.default.post(name: name, object: nil)
    }
}
