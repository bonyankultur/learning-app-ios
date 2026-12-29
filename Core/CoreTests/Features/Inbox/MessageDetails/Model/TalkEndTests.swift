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
import XCTest

final class TalkEndTests: XCTestCase {

    private var testee: TalkEnd!

    override func setUp() {
        super.setUp()
        testee = .init()
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    // MARK: - Place

    func test_isAtEnd() {
        // WHEN all messages have room
        XCTAssertEqual(makePlace(offset: -100, contentHeight: 300).isAtEnd, true)

        // WHEN the last one stands above the field
        XCTAssertEqual(makePlace(offset: 400, contentHeight: 1000).isAtEnd, true)
        XCTAssertEqual(makePlace(offset: 395, contentHeight: 1000).isAtEnd, true)

        // WHEN it lies behind the field
        XCTAssertEqual(makePlace(offset: 350, contentHeight: 1000).isAtEnd, false)
    }

    // MARK: - Scroll

    func test_mustScroll_whenTheRoomGetsSmaller_shouldBeTrueUntilTheEndIsThere() {
        let upright = makePlace(offset: -100, contentHeight: 450)
        let lying = makePlace(offset: -100, height: 500, contentHeight: 450)
        let lyingWithKeyboard = makePlace(offset: -100, height: 500, bottomInset: 300, contentHeight: 450)

        XCTAssertEqual(testee.mustScroll(from: upright, to: lying), true)
        // The keyboard comes in a second step, before the page has moved
        XCTAssertEqual(testee.mustScroll(from: lying, to: lyingWithKeyboard), true)

        // WHEN the page has moved
        let end = makePlace(offset: 250, height: 500, bottomInset: 300, contentHeight: 450)
        XCTAssertEqual(testee.mustScroll(from: lyingWithKeyboard, to: end), false)
        // THEN the next change of the room finds it at the end again
        XCTAssertEqual(testee.mustScroll(from: end, to: upright), false)
        XCTAssertEqual(testee.mustScroll(from: upright, to: lying), true)
    }

    func test_mustScroll_whenThePersonReadsFurtherUp_shouldBeFalse() {
        let end = makePlace(offset: 400, contentHeight: 1000)
        let furtherUp = makePlace(offset: 50, contentHeight: 1000)
        let lying = makePlace(offset: 50, height: 500, contentHeight: 1000)

        XCTAssertEqual(testee.mustScroll(from: end, to: furtherUp), false)
        XCTAssertEqual(testee.mustScroll(from: furtherUp, to: lying), false)

        // WHEN the person sends a message
        testee.didSend()
        let withNewMessage = makePlace(offset: 50, height: 500, contentHeight: 1100)
        // THEN
        XCTAssertEqual(testee.mustScroll(from: lying, to: withNewMessage), true)
    }

    // MARK: - Private helpers

    private func makePlace(
        offset: CGFloat,
        height: CGFloat = 800,
        bottomInset: CGFloat = 200,
        contentHeight: CGFloat
    ) -> TalkEnd.Place {
        .init(
            offset: offset,
            container: CGSize(width: height == 800 ? 600 : 900, height: height),
            topInset: 100,
            bottomInset: bottomInset,
            contentHeight: contentHeight
        )
    }
}
