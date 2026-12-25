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

@testable import Teacher
import XCTest

final class AttendanceHapticsTests: XCTestCase {

    private var testee: AttendanceHapticsLive!
    private var played: [AttendanceHapticsLive.Feedback] = []
    private var prepareCount = 0

    override func setUp() {
        super.setUp()
        played = []
        prepareCount = 0
        testee = .init(
            prepare: { [unowned self] in prepareCount += 1 },
            play: { [unowned self] in played.append($0) }
        )
    }

    override func tearDown() {
        testee.secondTap?.invalidate()
        testee = nil
        super.tearDown()
    }

    func test_prepare_shouldPlayNothing() {
        testee.prepare()

        XCTAssertEqual(prepareCount, 1)
        XCTAssertEqual(played, [])
    }

    func test_markDidChange_shouldFeelDifferentForEachMark() {
        // WHEN
        testee.markDidChange(to: .init(attendance: .present))
        // THEN
        XCTAssertEqual(played, [.tap(.light, intensity: 1)])

        // WHEN
        played = []
        testee.markDidChange(to: .init(attendance: .absent))
        // THEN
        XCTAssertEqual(played, [.tap(.heavy, intensity: 1)])

        // WHEN
        played = []
        testee.markDidChange(to: .init(attendance: nil))
        // THEN
        XCTAssertEqual(played, [.tap(.soft, intensity: 0.4)])
        XCTAssertNil(testee.secondTap)
    }

    func test_markDidChange_whenLate_shouldTapTwice() throws {
        testee.markDidChange(to: .init(attendance: .late))
        XCTAssertEqual(played, [.tap(.medium, intensity: 1)])

        let secondTap = try XCTUnwrap(testee.secondTap)
        XCTAssertEqual(secondTap.fireDate.timeIntervalSinceNow, 0.1, accuracy: 0.1)
        secondTap.fire()
        XCTAssertEqual(played, [.tap(.medium, intensity: 1), .tap(.medium, intensity: 1)])
        XCTAssertNil(testee.secondTap)
    }

    func test_nextHaptic_shouldStopTheSecondTapOfLate() throws {
        testee.markDidChange(to: .init(attendance: .late))
        let secondTap = try XCTUnwrap(testee.secondTap)

        testee.markDidChange(to: .init(attendance: nil))

        XCTAssertEqual(secondTap.isValid, false)
        XCTAssertNil(testee.secondTap)
        XCTAssertEqual(played, [.tap(.medium, intensity: 1), .tap(.soft, intensity: 0.4)])
    }

    func test_answersOfTheServer() {
        testee.markWasNotSaved()
        testee.restWasSaved()

        XCTAssertEqual(played, [.error, .success])
    }
}
