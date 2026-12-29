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

        XCTAssertEqual(testee.move(from: upright, to: lying), .to(offset: 150))
        // The keyboard comes in a second step, before the page has moved
        XCTAssertEqual(testee.move(from: lying, to: lyingWithKeyboard), .to(offset: 250))

        // WHEN the page has moved
        let end = makePlace(offset: 250, height: 500, bottomInset: 300, contentHeight: 450)
        XCTAssertEqual(testee.move(from: lyingWithKeyboard, to: end), .none)
        // THEN the next change of the room finds it at the end again
        XCTAssertEqual(testee.move(from: end, to: upright), .none)
        XCTAssertEqual(testee.move(from: upright, to: lying), .to(offset: 150))
    }

    func test_move_whenThePersonReadsFurtherUp_shouldStayThere() {
        let end = makePlace(offset: 400, contentHeight: 1000)
        let furtherUp = makePlace(offset: 50, contentHeight: 1000)
        let lying = makePlace(offset: 50, height: 500, contentHeight: 1000)

        XCTAssertEqual(testee.move(from: end, to: furtherUp), .none)
        XCTAssertEqual(testee.move(from: furtherUp, to: lying), .none)

        // WHEN the page stands still, and VoiceOver goes back to the end
        XCTAssertEqual(testee.didSettle(at: lying), .none)
        XCTAssertEqual(testee.move(from: furtherUp, to: end), .none)
        // THEN
        XCTAssertEqual(testee.move(from: end, to: lying), .to(offset: 700))

        // WHEN the person sends a message from further up
        testee.didScroll(isAtEnd: false, part: 0.25)
        testee.didSend()
        let withNewMessage = makePlace(offset: 50, height: 500, contentHeight: 1100)
        // THEN
        XCTAssertEqual(testee.move(from: lying, to: withNewMessage), .to(offset: 800))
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
        XCTAssertEqual(testee.move(from: furtherUp, to: lying), .to(offset: 125))

        // WHEN iOS goes to the end during the turn
        XCTAssertEqual(testee.move(from: lying, to: lyingAtEnd), .none)
        // THEN the place is not forgotten
        XCTAssertEqual(testee.move(from: lyingAtEnd, to: furtherUp), .to(offset: 150))

        // WHEN the person goes back to the end
        testee.didScroll(isAtEnd: true, part: 0.75)
        // THEN
        XCTAssertEqual(testee.move(from: lyingAtEnd, to: furtherUp), .to(offset: 400))
    }

    // MARK: - Measured on an iPad

    func test_isAtEnd_onAnIPad() {
        XCTAssertEqual(makeIPadPlace(offset: 4221.5).isAtEnd, true)
        XCTAssertEqual(makeIPadPlace(offset: 4581.5, isLying: true).isAtEnd, true)
        // With the full keyboard
        XCTAssertEqual(makeIPadPlace(offset: 4983.5, isLying: true, height: 158).isAtEnd, true)

        // WHEN it is the end of the upright page
        XCTAssertEqual(makeIPadPlace(offset: 4221.5, isLying: true).isAtEnd, false)
    }

    func test_move_whenAnIPadIsTurned_shouldLeaveThePlaceThatIOSHasFound() {
        let upright = makeIPadPlace(offset: 4221.5)
        let lying = makeIPadPlace(offset: 4581.5, isLying: true)

        XCTAssertEqual(testee.move(from: upright, to: lying), .none)

        // WHEN it is turned back, and iOS has not moved the page yet
        XCTAssertEqual(testee.move(from: lying, to: makeIPadPlace(offset: 4581.5)), .to(offset: 4221.5))

        // WHEN it is turned once more
        XCTAssertEqual(testee.move(from: upright, to: lying), .none)
    }

    func test_move_whenAnIPadIsTurnedAndIOSDoesNotMoveThePage_shouldTakeTheEndOfTheNewRoom() {
        let upright = makeIPadPlace(offset: 4221.5)

        XCTAssertEqual(testee.move(from: upright, to: makeIPadPlace(offset: 4221.5, isLying: true)), .to(offset: 4581.5))
    }

    func test_move_withTheFullKeyboard_shouldFollowEachStep() {
        let upright = makeIPadPlace(offset: 4538.5, height: 603)
        let lying = makeIPadPlace(offset: 4538.5, isLying: true)
        let withKeyboard = makeIPadPlace(offset: 4581.5, isLying: true, height: 243)
        let withWords = makeIPadPlace(offset: 4898.5, isLying: true, height: 158)

        XCTAssertEqual(testee.move(from: upright, to: lying), .to(offset: 4581.5))
        XCTAssertEqual(testee.move(from: lying, to: withKeyboard), .to(offset: 4898.5))
        XCTAssertEqual(testee.move(from: withKeyboard, to: withWords), .to(offset: 4983.5))

        // WHEN the page is there
        let end = makeIPadPlace(offset: 4983.5, isLying: true, height: 158)
        XCTAssertEqual(testee.move(from: withWords, to: end), .none)
        // THEN the way back finds it too
        XCTAssertEqual(testee.move(from: end, to: makeIPadPlace(offset: 4983.5)), .to(offset: 4221.5))
    }

    func test_move_whenTheClockWasTapped_shouldNotGoToTheNewestMessage() {
        let end = makeIPadPlace(offset: 4221.5)
        let top = makeIPadPlace(offset: -140)
        // Else SwiftUI would not tell it
        XCTAssertNotEqual(end, top)

        // WHEN iOS goes to the oldest message without a finger on the page
        XCTAssertEqual(testee.move(from: end, to: top), .none)
        // THEN
        XCTAssertEqual(testee.move(from: top, to: makeIPadPlace(offset: -140, isLying: true)), .none)
    }

    func test_move_whenAShortTalkHasNoRoomLyingOnly_shouldShowTheNewestMessage() {
        let upright = makeIPadPlace(offset: -140, contentHeight: 700)
        let lying = makeIPadPlace(offset: -140, isLying: true, contentHeight: 700)

        XCTAssertEqual(testee.move(from: upright, to: lying), .to(offset: 0))
        XCTAssertEqual(testee.move(from: lying, to: makeIPadPlace(offset: 0, isLying: true, contentHeight: 700)), .none)
        XCTAssertEqual(testee.move(from: lying, to: upright), .none)
        XCTAssertEqual(testee.move(from: upright, to: lying), .to(offset: 0))
    }

    /// The empty space above few messages is a part of the top inset, and it goes later than the room gets smaller.
    func test_move_whenTheEmptySpaceAboveAShortTalkGoesLater_shouldStillShowTheNewestMessage() {
        let upright = makeIPadPlace(offset: -360, topInset: 360, contentHeight: 700)
        let lying = makeIPadPlace(offset: -360, isLying: true, topInset: 360, contentHeight: 700)
        let lyingWithoutSpace = makeIPadPlace(offset: -220, isLying: true, contentHeight: 700)
        let end = makeIPadPlace(offset: 0, isLying: true, contentHeight: 700)

        XCTAssertEqual(testee.move(from: upright, to: lying), .to(offset: -220))
        XCTAssertNotEqual(lying, lyingWithoutSpace)
        XCTAssertEqual(testee.move(from: lying, to: lyingWithoutSpace), .to(offset: 0))
        XCTAssertEqual(testee.move(from: lyingWithoutSpace, to: end), .none)

        // WHEN it is turned back, and the space comes later too
        XCTAssertEqual(testee.move(from: end, to: makeIPadPlace(offset: 0, contentHeight: 700)), .none)
        XCTAssertEqual(testee.move(from: makeIPadPlace(offset: 0, contentHeight: 700), to: upright), .none)
        // THEN the next turn is right again
        XCTAssertEqual(testee.move(from: upright, to: lying), .to(offset: -220))
        XCTAssertEqual(testee.move(from: lying, to: lyingWithoutSpace), .to(offset: 0))
    }

    func test_move_whenTheEmptySpaceGoesLater_shouldKeepThePartThatThePersonReads() {
        testee.didScroll(isAtEnd: false, part: 0.1)
        let upright = makeIPadPlace(offset: -360, topInset: 360, contentHeight: 700)
        let lying = makeIPadPlace(offset: -360, isLying: true, topInset: 360, contentHeight: 700)

        XCTAssertEqual(testee.move(from: upright, to: lying), .to(offset: -290))
        XCTAssertEqual(testee.move(from: lying, to: makeIPadPlace(offset: -290, isLying: true, contentHeight: 700)), .to(offset: -70))
    }

    func test_move_whenThePersonPullsToLoadThePageAgain_shouldNotGoBackToAnEarlierPart() {
        testee.didScroll(isAtEnd: false, part: 0.5)
        let upright = makeIPadPlace(offset: 2500.75)
        XCTAssertEqual(testee.move(from: makeIPadPlace(offset: 2500.75, isLying: true), to: upright), .to(offset: 2500.75))

        // WHEN the finger pulls at the top, and the sign for loading takes some room there
        testee.willScroll()
        // THEN
        XCTAssertEqual(testee.move(from: upright, to: makeIPadPlace(offset: -200, topInset: 200)), .none)
    }

    func test_move_whenAMessageMakesAShortTalkLongerThanTheScreen_shouldShowIt() {
        // As measured: 336 points of messages, and 584 of empty space
        let short = makeIPadPlace(offset: -724, topInset: 724, contentHeight: 336)
        let long = makeIPadPlace(offset: -724, topInset: 724, contentHeight: 1000)

        XCTAssertEqual(testee.move(from: short, to: long), .to(offset: -644))
        XCTAssertEqual(testee.move(from: long, to: makeIPadPlace(offset: -644, contentHeight: 1000)), .to(offset: -60))
    }

    func test_latest_shouldBeForgottenWhenThePersonMovesThePage() {
        let upright = makeIPadPlace(offset: 4221.5)
        let lying = makeIPadPlace(offset: 4221.5, isLying: true)
        XCTAssertEqual(testee.move(from: upright, to: lying), .to(offset: 4581.5))
        XCTAssertEqual(testee.latest, .to(offset: 4581.5))

        testee.didScroll(isAtEnd: false, part: 0.5)

        XCTAssertEqual(testee.latest, .none)
    }

    func test_move_whenThePersonReadsFurtherUpOnAnIPad_shouldKeepThePartInEachTurn() {
        testee.didScroll(isAtEnd: false, part: 0.5)

        for _ in 1...3 {
            let upright = makeIPadPlace(offset: 2500.75)
            let lying = makeIPadPlace(offset: 2500.75, isLying: true)
            XCTAssertEqual(testee.move(from: upright, to: lying), .to(offset: 2500.75))
            XCTAssertEqual(testee.move(from: lying, to: upright), .to(offset: 2500.75))
        }
    }

    // MARK: - Back at the newest message

    func test_arrivals_shouldCountEachWayBackOnce() {
        let end = makeIPadPlace(offset: 4221.5)
        let furtherUp = makeIPadPlace(offset: 1000)

        // WHEN the person has never been away
        testee.didScroll(isAtEnd: true, part: 1)
        XCTAssertEqual(testee.arrivals, 0)

        // WHEN a finger goes up, and back over the end
        testee.willScroll()
        XCTAssertEqual(testee.move(from: end, to: furtherUp), .none)
        XCTAssertEqual(testee.move(from: furtherUp, to: end), .none)
        // THEN it counts when the page stands still
        XCTAssertEqual(testee.arrivals, 0)
        testee.didStop()
        testee.didScroll(isAtEnd: true, part: 0.8)
        XCTAssertEqual(testee.arrivals, 1)

        // WHEN VoiceOver does it
        XCTAssertEqual(testee.move(from: end, to: furtherUp), .none)
        XCTAssertEqual(testee.move(from: furtherUp, to: end), .none)
        XCTAssertEqual(testee.arrivals, 2)

        // WHEN a send brings the page there
        testee.didScroll(isAtEnd: false, part: 0.2)
        testee.didSend()
        testee.didSend()
        XCTAssertEqual(testee.arrivals, 3)
    }

    func test_arrivals_whenTheIPadIsTurned_shouldNotCount() {
        let upright = makeIPadPlace(offset: 4221.5)
        let lying = makeIPadPlace(offset: 4581.5, isLying: true)
        let tooHigh = makeIPadPlace(offset: 4221.5, isLying: true)

        _ = testee.move(from: upright, to: lying)
        _ = testee.move(from: lying, to: tooHigh)
        _ = testee.move(from: tooHigh, to: lying)

        XCTAssertEqual(testee.arrivals, 0)
    }

    // MARK: - Until the page stands still

    /// The keyboard was closed, and the iPad was turned at once. iOS moved the page 18 milliseconds after the turn, in the same room.
    func test_move_whenIOSMovesThePageInTheMiddleOfATurn_shouldStillEndAtTheNewestMessage() {
        let steps: [(place: TalkEnd.Place, move: TalkEnd.Move)] = [
            (makeIPadPlace(offset: 4581.5, isLying: true), .none),
            (makeIPadPlace(offset: 4221.5, isLying: true), .to(offset: 4581.5)),
            (makeIPadPlace(offset: 4221.5, isLying: true, height: 509), .to(offset: 4632.5)),
            (makeIPadPlace(offset: 4221.5, isLying: true, height: 266.5), .to(offset: 4875)),
            (makeIPadPlace(offset: 4221.5, isLying: true, height: 279.5), .to(offset: 4862)),
            (makeIPadPlace(offset: 4223.5, isLying: true, height: 506), .to(offset: 4635.5)),
            (makeIPadPlace(offset: 4223.5, isLying: true), .to(offset: 4581.5))
        ]
        var old = makeIPadPlace(offset: 4272.5, height: 869)

        for (index, step) in steps.enumerated() {
            XCTAssertEqual(testee.move(from: old, to: step.place), step.move, "step \(index)")
            old = step.place
        }
    }

    func test_didSettle_shouldPutRightWhatNoStepHasTold() {
        let upright = makeIPadPlace(offset: 4221.5)
        let lying = makeIPadPlace(offset: 4581.5, isLying: true)
        XCTAssertEqual(testee.move(from: upright, to: lying), .none)

        XCTAssertEqual(testee.didSettle(at: makeIPadPlace(offset: 4221.5, isLying: true)), .to(offset: 4581.5))
        // Only once for each change
        XCTAssertEqual(testee.didSettle(at: makeIPadPlace(offset: 4221.5, isLying: true)), .none)

        // WHEN the page is right
        XCTAssertEqual(testee.move(from: lying, to: upright), .none)
        XCTAssertEqual(testee.didSettle(at: upright), .none)
    }

    func test_didSettle_whenThePersonReadsFurtherUp_shouldKeepTheirPartAfterATurnOnly() {
        testee.didScroll(isAtEnd: false, part: 0.5)
        let upright = makeIPadPlace(offset: 2500.75)
        let lying = makeIPadPlace(offset: 2500.75, isLying: true)

        _ = testee.move(from: upright, to: lying)
        XCTAssertEqual(testee.didSettle(at: makeIPadPlace(offset: 2000, isLying: true)), .to(offset: 2500.75))

        // WHEN the keyboard comes
        XCTAssertEqual(testee.move(from: lying, to: makeIPadPlace(offset: 2000, isLying: true, height: 158)), .none)
        XCTAssertEqual(testee.didSettle(at: makeIPadPlace(offset: 2000, isLying: true, height: 158)), .none)
    }

    func test_didSettle_whenAFingerHasTakenThePage_shouldLeaveIt() {
        let upright = makeIPadPlace(offset: 4221.5)
        let lying = makeIPadPlace(offset: 4581.5, isLying: true)
        _ = testee.move(from: upright, to: lying)

        testee.willScroll()
        XCTAssertEqual(testee.didSettle(at: makeIPadPlace(offset: 3000, isLying: true)), .none)

        // WHEN the finger moves the page away from the newest message, and the room changes then
        XCTAssertEqual(testee.move(from: lying, to: makeIPadPlace(offset: 3000, isLying: true)), .none)
        let withoutKeyboard = makeIPadPlace(offset: 3000, isLying: true, height: 580)
        XCTAssertEqual(testee.move(from: makeIPadPlace(offset: 3000, isLying: true), to: withoutKeyboard), .none)
        // THEN
        XCTAssertEqual(testee.didSettle(at: withoutKeyboard), .none)
    }

    func test_move_afterATapOnThePage_shouldKnowTheNextTurnAgain() {
        testee.willScroll()
        testee.didStop()
        let upright = makeIPadPlace(offset: 4221.5)
        let lying = makeIPadPlace(offset: 4581.5, isLying: true)
        XCTAssertEqual(testee.move(from: upright, to: lying), .none)

        XCTAssertEqual(testee.move(from: lying, to: makeIPadPlace(offset: 4221.5, isLying: true)), .to(offset: 4581.5))
    }

    func test_move_whenTheClockWasTappedAndTheIPadIsTurned_shouldNeverGoToTheNewestMessage() {
        let end = makeIPadPlace(offset: 4221.5)
        let top = makeIPadPlace(offset: -140)
        XCTAssertEqual(testee.move(from: end, to: top), .none)
        let lying = makeIPadPlace(offset: -140, isLying: true)
        XCTAssertEqual(testee.move(from: top, to: lying), .none)

        // WHEN iOS goes over the end for a moment
        XCTAssertEqual(testee.move(from: lying, to: makeIPadPlace(offset: 4581.5, isLying: true)), .none)
        XCTAssertEqual(testee.move(from: makeIPadPlace(offset: 4581.5, isLying: true), to: lying), .none)

        XCTAssertEqual(testee.didSettle(at: lying), .none)
    }

    // MARK: - Scroll view

    func test_make_shouldNeverMoveTheTalkToTheSide() {
        let scrollView = makeScrollView(contentHeight: 1000)

        XCTAssertEqual(scrollView.make(.to(offset: 400), contentHeight: 1000), true)
        XCTAssertEqual(scrollView.contentOffset, CGPoint(x: -320, y: 400))

        XCTAssertEqual(scrollView.make(.none, contentHeight: 1000), true)
        XCTAssertEqual(scrollView.contentOffset, CGPoint(x: -320, y: 400))

        // WHEN the messages are not in it yet
        XCTAssertEqual(scrollView.make(.to(offset: 4221.5), contentHeight: 5281.5), false)
        // THEN
        XCTAssertEqual(scrollView.contentOffset, CGPoint(x: -320, y: 400))
    }

    func test_moveToEnd() {
        // WHEN the talk is longer than the screen
        var scrollView = makeScrollView(contentHeight: 1000)
        scrollView.moveToEnd()
        XCTAssertEqual(scrollView.contentOffset, CGPoint(x: -320, y: 750))

        // WHEN all messages have room
        scrollView = makeScrollView(contentHeight: 90)
        scrollView.moveToEnd()
        XCTAssertEqual(scrollView.contentOffset, CGPoint(x: -320, y: -100))
    }

    func test_placeInTalk_shouldBeTheSameAsTheOneOfSwiftUI() {
        let scrollView = UIScrollView(frame: CGRect(x: 0, y: 0, width: 1180, height: 820))
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.contentInset = UIEdgeInsets(top: 140, left: 320, bottom: 120, right: 0)
        scrollView.contentSize = CGSize(width: 860, height: 5281.5)
        scrollView.contentOffset = CGPoint(x: -320, y: 4581.5)

        XCTAssertEqual(scrollView.placeInTalk, makeIPadPlace(offset: 4581.5, isLying: true))
        XCTAssertEqual(scrollView.placeInTalk.isAtEnd, true)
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

    /// The numbers of a long talk on an iPad Air with 11 inches.
    private func makeIPadPlace(offset: CGFloat, isLying: Bool = false, height: CGFloat? = nil, topInset: CGFloat = 140, contentHeight: CGFloat = 5281.5) -> TalkEnd.Place {
        .init(
            offset: offset,
            container: isLying ? CGSize(width: 860, height: height ?? 560) : CGSize(width: 500, height: height ?? 920),
            topInset: topInset,
            contentHeight: contentHeight
        )
    }

    private func makePlace(
        offset: CGFloat,
        // Of the whole screen
        height: CGFloat = 800,
        bottomInset: CGFloat = 200,
        contentHeight: CGFloat
    ) -> TalkEnd.Place {
        .init(
            offset: offset,
            container: CGSize(width: height == 800 ? 600 : 900, height: height - 100 - bottomInset),
            topInset: 100,
            contentHeight: contentHeight
        )
    }
}
