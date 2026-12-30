//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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

final class BackgroundSessionCompletionTests: XCTestCase {

    private var testee: BackgroundSessionCompletion!
    private var count = 0
    private var idleCount = 0

    override func setUp() {
        super.setUp()
        count = 0
        idleCount = 0
        make(longestWait: 60)
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    func test_whenAllAnswersAreHereAndNothingRuns_shouldCallItOnceOnTheMainThread() {
        testee.add { [unowned self] in
            XCTAssertEqual(Thread.isMainThread, true)
            count += 1
        }
        drainMainQueue()
        XCTAssertEqual(count, 0)
        XCTAssertEqual(testee.isBusy, true)

        // WHEN
        DispatchQueue.global().sync { testee.didGetAllAnswers() }
        testee.didGetAllAnswers()
        drainMainQueue()
        // THEN
        XCTAssertEqual(count, 1)
        XCTAssertEqual(testee.isBusy, false)
    }

    /// Two files in one hand-in: the first one ends with "not finished", and the second one hands in.
    func test_whenOneOfTwoHasEnded_shouldWaitForTheOtherOne() {
        testee.add { [unowned self] in count += 1 }

        // WHEN the first one has ended before the second one begins
        testee.begin().end()
        drainMainQueue()
        // THEN
        XCTAssertEqual(count, 0)

        // WHEN all answers are here, but the second one is on its way to the server
        let second = testee.begin()
        testee.didGetAllAnswers()
        drainMainQueue()
        // THEN
        XCTAssertEqual(count, 0)
        XCTAssertEqual(idleCount, 1)

        // WHEN it ends, and iOS stops it in the same moment
        second.end()
        second.end()
        drainMainQueue()
        // THEN
        XCTAssertEqual(count, 1)
        XCTAssertEqual(idleCount, 2)
    }

    func test_whenAHandInNeedsTooLong_shouldCallItInTime() {
        make(longestWait: 0.3)
        let work = testee.begin()
        testee.didGetAllAnswers()
        testee.add { [unowned self] in count += 1 }
        drainMainQueue()
        XCTAssertEqual(count, 0)

        waitUntil(5) { count > 0 }
        XCTAssertEqual(count, 1)

        // WHEN it ends later
        work.end()
        testee.didGetAllAnswers()
        drainMainQueue()
        // THEN
        XCTAssertEqual(count, 1)
    }

    // MARK: - Private helpers

    private func make(longestWait: TimeInterval) {
        testee = .init(longestWait: longestWait)
        testee.didBecomeIdle = { [unowned self] in idleCount += 1 }
    }
}
