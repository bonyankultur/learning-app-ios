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

    func test_move_whenTheRoomGetsSmaller_shouldGoToTheEndUntilItIsThere() {
        let upright = makePlace(offset: -100, contentHeight: 450)
        let lying = makePlace(offset: -100, height: 500, contentHeight: 450)
        let lyingWithKeyboard = makePlace(offset: -100, height: 500, bottomInset: 300, contentHeight: 450)

        XCTAssertEqual(testee.move(from: upright, to: lying), .toEnd)
        // The keyboard comes in a second step, before the page has moved
        XCTAssertEqual(testee.move(from: lying, to: lyingWithKeyboard), .toEnd)

        // WHEN the page has moved
        let end = makePlace(offset: 250, height: 500, bottomInset: 300, contentHeight: 450)
        XCTAssertEqual(testee.move(from: lyingWithKeyboard, to: end), .none)
        // THEN the next change of the room finds it at the end again
        XCTAssertEqual(testee.move(from: end, to: upright), .none)
        XCTAssertEqual(testee.move(from: upright, to: lying), .toEnd)
    }

    func test_move_whenThePersonReadsFurtherUp_shouldStayThere() {
        let end = makePlace(offset: 400, contentHeight: 1000)
        let furtherUp = makePlace(offset: 50, contentHeight: 1000)
        let lying = makePlace(offset: 50, height: 500, contentHeight: 1000)

        XCTAssertEqual(testee.move(from: end, to: furtherUp), .none)
        XCTAssertEqual(testee.move(from: furtherUp, to: lying), .none)

        // WHEN VoiceOver goes back to the end
        XCTAssertEqual(testee.move(from: furtherUp, to: end), .none)
        // THEN
        XCTAssertEqual(testee.move(from: end, to: lying), .toEnd)

        // WHEN the person sends a message from further up
        testee.didScroll(isAtEnd: false, part: 0.25)
        testee.didSend()
        let withNewMessage = makePlace(offset: 50, height: 500, contentHeight: 1100)
        // THEN
        XCTAssertEqual(testee.move(from: lying, to: withNewMessage), .toEnd)
    }

    func test_move_whenThePersonReadsFurtherUpAndTurnsTheIPad_shouldGoBackToTheirPart() {
        let furtherUp = makePlace(offset: 50, contentHeight: 1000)
        let withKeyboard = makePlace(offset: 50, bottomInset: 400, contentHeight: 1000)
        let lying = makePlace(offset: 50, height: 500, contentHeight: 900)
        let lyingAtEnd = makePlace(offset: 600, height: 500, contentHeight: 900)

        // WHEN
        testee.didScroll(isAtEnd: false, part: 0.25)
        // THEN only a turn moves the page
        XCTAssertEqual(testee.move(from: furtherUp, to: withKeyboard), .none)
        XCTAssertEqual(testee.move(from: furtherUp, to: lying), .toPart(0.25))

        // WHEN iOS goes to the end during the turn
        XCTAssertEqual(testee.move(from: lying, to: lyingAtEnd), .none)
        // THEN the place is not forgotten
        XCTAssertEqual(testee.move(from: lyingAtEnd, to: furtherUp), .toPart(0.25))

        // WHEN the person goes back to the end
        testee.didScroll(isAtEnd: true, part: 0.75)
        // THEN
        XCTAssertEqual(testee.move(from: lyingAtEnd, to: furtherUp), .toEnd)
    }

    // MARK: - Scroll view

    func test_make_shouldNeverMoveTheTalkToTheSide() {
        let scrollView = makeScrollView(contentHeight: 1000)

        scrollView.make(.toEnd)
        XCTAssertEqual(scrollView.contentOffset, CGPoint(x: -320, y: 750))

        scrollView.make(.toPart(0.5))
        XCTAssertEqual(scrollView.contentOffset, CGPoint(x: -320, y: 400))

        // WHEN the talk is shorter than before
        scrollView.make(.toPart(0.99))
        // THEN
        XCTAssertEqual(scrollView.contentOffset, CGPoint(x: -320, y: 750))

        scrollView.make(.none)
        XCTAssertEqual(scrollView.contentOffset, CGPoint(x: -320, y: 750))
    }

    func test_make_whenAllMessagesHaveRoom_shouldLeaveThem() {
        let scrollView = makeScrollView(contentHeight: 90)

        scrollView.make(.toEnd)
        scrollView.make(.toPart(0.5))

        XCTAssertEqual(scrollView.contentOffset, CGPoint(x: -320, y: -100))
    }

    func test_takeBackFromTheSide_shouldChangeOnlyThat() {
        let scrollView = makeScrollView(contentHeight: 1000)
        scrollView.contentOffset = CGPoint(x: -640, y: 42)

        scrollView.takeBackFromTheSide()

        XCTAssertEqual(scrollView.contentOffset, CGPoint(x: -320, y: 42))
    }

    // MARK: - Private helpers

    /// Beside a list with a width of 320, as on an iPad.
    private func makeScrollView(contentHeight: CGFloat) -> UIScrollView {
        let scrollView = UIScrollView(frame: CGRect(x: 0, y: 0, width: 860, height: 300))
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.contentInset = UIEdgeInsets(top: 100, left: 320, bottom: 50, right: 0)
        scrollView.contentSize = CGSize(width: 540, height: contentHeight)
        scrollView.contentOffset = CGPoint(x: -320, y: -100)
        return scrollView
    }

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
