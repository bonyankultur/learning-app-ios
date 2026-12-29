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

final class LivelineRulesTests: XCTestCase {

    private var random: Double!
    private var testee: LivelineRules!

    override func setUp() {
        super.setUp()
        random = 0
        testee = .init { [unowned self] in random }
    }

    override func tearDown() {
        testee = nil
        random = nil
        super.tearDown()
    }

    // MARK: - Signals

    func test_signal_shouldKnowTheThreeKinds() {
        XCTAssertEqual(LivelineRules.signal(in: #"{"v":1,"type":"ready"}"#), .ready)
        XCTAssertEqual(LivelineRules.signal(in: #"{"v":1,"type":"conversation","id":"42"}"#), .conversation(id: "42"))
        XCTAssertEqual(LivelineRules.signal(in: #"{"v":1,"type":"unread"}"#), .unread)
        XCTAssertEqual(LivelineRules.signal(in: #"{"v":1,"type":"unread","more":7}"#), .unread)
    }

    func test_signal_whenItIsUnknown_shouldBeNil() {
        for text in [
            "",
            "ready",
            #"{"type":"ready"}"#,
            #"{"v":2,"type":"ready"}"#,
            #"{"v":1,"type":"something new"}"#,
            #"{"v":1,"type":"conversation"}"#,
            #"{"v":1,"type":"conversation","id":""}"#,
            #"{"v":1,"type":"conversation","id":42}"#,
            #"{"v":1,"type":"conversation","id":"42/../7"}"#
        ] {
            XCTAssertEqual(LivelineRules.signal(in: text), nil, text)
        }
    }

    // MARK: - Status

    func test_status() {
        let on = Data(#"{"v":1,"on":true}"#.utf8)

        XCTAssertEqual(LivelineRules.status(httpStatus: 200, body: on), .on)
        XCTAssertEqual(LivelineRules.status(httpStatus: 200, body: Data(#"{"v":1,"on":false}"#.utf8)), .off)
        XCTAssertEqual(LivelineRules.status(httpStatus: 200, body: Data(#"{"v":2,"on":true}"#.utf8)), .off)
        XCTAssertEqual(LivelineRules.status(httpStatus: 200, body: Data("<html>".utf8)), .off)
        XCTAssertEqual(LivelineRules.status(httpStatus: 404, body: on), .off)
        XCTAssertEqual(LivelineRules.status(httpStatus: 302, body: on), .off)
        XCTAssertEqual(LivelineRules.status(httpStatus: 502, body: nil), .unknown)
        XCTAssertEqual(LivelineRules.status(httpStatus: 429, body: nil), .unknown)
        XCTAssertEqual(LivelineRules.status(httpStatus: nil, body: nil), .unknown)
    }

    // MARK: - End

    func test_end_shouldReadTheCodeAndThenTheReason() {
        XCTAssertEqual(LivelineRules.end(closeCode: 4401, reason: "4429", httpStatus: 101), .code(4401))
        XCTAssertEqual(LivelineRules.end(closeCode: 0, reason: "4401", httpStatus: 101), .code(4401))
        XCTAssertEqual(LivelineRules.end(closeCode: 1005, reason: "4410", httpStatus: 101), .code(4410))
        XCTAssertEqual(LivelineRules.end(closeCode: 1001, reason: "some words", httpStatus: 101), .code(1001))
        XCTAssertEqual(LivelineRules.end(closeCode: 0, reason: nil, httpStatus: 502), .refused(httpStatus: 502))
        XCTAssertEqual(LivelineRules.end(closeCode: 0, reason: nil, httpStatus: 101), .network)
        XCTAssertEqual(LivelineRules.end(closeCode: nil, reason: nil, httpStatus: nil), .network)
    }

    // MARK: - Steps

    func test_step_whenTheNetworkBreaks_shouldWaitLongerEachTime() {
        XCTAssertEqual((1...9).map { _ in wait(after: .network) }, [1, 2, 4, 8, 16, 32, 60, 60, 60])

        // WHEN the line has lasted
        testee.didLast()
        // THEN
        XCTAssertEqual(wait(after: .network), 1)
    }

    func test_step_shouldTakeUpToHalfOfTheWaitAwayAtRandom() {
        random = 1
        XCTAssertEqual((1...8).map { _ in wait(after: .code(1006)) }, [0.5, 1, 2, 4, 8, 16, 30, 30])
    }

    func test_step_whenALineEndsSoonAfterItWasReady_shouldNotStartTheWaitsFromTheBeginning() {
        _ = testee.step(after: .network)

        // WHEN nobody has called `didLast`
        XCTAssertEqual(wait(after: .network), 2)
    }

    func test_step_whenTheServerGoes_shouldSpreadTheFirstTryOverSeconds() {
        XCTAssertEqual(wait(after: .code(1001)), 1)
        XCTAssertEqual(wait(after: .code(1001)), 2)

        testee.didLast()
        random = 1
        XCTAssertEqual(wait(after: .code(1001)), 5)
    }

    func test_step_whenTheServerIsBusy_shouldBeLikeANetworkFault() {
        XCTAssertEqual(wait(after: .code(1013)), 1)
        XCTAssertEqual(wait(after: .refused(httpStatus: 502)), 2)
    }

    func test_step_whenThereAreTooManyLines_shouldWaitAtLeastAMinute() {
        XCTAssertEqual(wait(after: .code(4429)), 60)
        XCTAssertEqual(wait(after: .refused(httpStatus: 429)), 60)
        random = 1
        XCTAssertEqual(wait(after: .code(4429)), 90)
    }

    func test_step_whenItIsSwitchedOff_shouldStop() {
        XCTAssertEqual(testee.step(after: .code(4410)), .stop)
        XCTAssertEqual(testee.step(after: .refused(httpStatus: 404)), .stop)
    }

    func test_step_whenTheKeyIsRefused_shouldRenewItOnceInARow() {
        // WHEN the key ends each hour
        XCTAssertEqual(testee.step(after: .code(4401)), .renewKey)
        testee.didLast()
        XCTAssertEqual(testee.step(after: .refused(httpStatus: 401)), .renewKey)

        // WHEN the new key is refused too
        XCTAssertEqual(testee.step(after: .code(4401)), .stop)
    }

    func test_renewalDidFail_shouldNotCountAsARefusalOfTheNewKey() {
        XCTAssertEqual(testee.step(after: .code(4401)), .renewKey)
        XCTAssertEqual(testee.renewalDidFail(), .tryAgain(after: 1))

        XCTAssertEqual(testee.step(after: .code(4401)), .renewKey)
    }

    // MARK: - Private helpers

    private func wait(after end: LivelineRules.End) -> TimeInterval? {
        guard case .tryAgain(let wait) = testee.step(after: end) else { return nil }
        return wait
    }
}
