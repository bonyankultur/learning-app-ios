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

final class EmergencyContactTests: XCTestCase {

    // MARK: - Relation

    func test_relationText() {
        let texts = ["mother", "father", "grandparent", "sibling", "aunt_or_uncle"].map { makeContact(relation: $0).relationText }
        XCTAssertEqual(texts, ["Mother", "Father", "Grandparent", "Sibling", "Aunt or uncle"])

        // WHEN there is no line for it
        XCTAssertEqual(makeContact(relation: "other").relationText, nil)
        XCTAssertEqual(makeContact(relation: "some new word").relationText, nil)
        XCTAssertEqual(makeContact(relation: nil).relationText, nil)
    }

    func test_firstName() {
        XCTAssertEqual(makeContact(name: "first middle last").firstName, "first")
        XCTAssertEqual(makeContact(name: "first").firstName, "first")
    }

    // MARK: - Account

    func test_canvasUserID_shouldBeThereOnlyIfTheServerSaysIt() throws {
        let ids = try ["\"30\"", "null", "30", "\"\"", "\"30,31\"", "\"course_42\"", "\"-30\"", "[\"30\"]"].map { value in
            let data = Data("{\"order\": 1, \"name\": \"name 1\", \"mobile\": \"+46701740605\", \"canvas_user_id\": \(value)}".utf8)
            let contact = try JSONDecoder().decode(EmergencyContact.self, from: data)
            // The number to call is there in each case
            XCTAssertEqual(contact.mobile, "+46701740605", value)
            return contact.canvasUserID
        }
        XCTAssertEqual(ids, ["30", nil, nil, nil, nil, nil, nil, nil])

        // WHEN the server is older
        let data = Data("{\"order\": 2, \"name\": \"name 2\"}".utf8)
        XCTAssertEqual(try JSONDecoder().decode(EmergencyContact.self, from: data), EmergencyContact(order: 2, name: "name 2", relation: nil, mobile: nil))
    }

    // MARK: - Number

    func test_callURL_shouldBeThereOnlyForAPlusAndDigits() {
        XCTAssertEqual(PhoneNumber("+46701740605").callURL?.absoluteString, "tel:+46701740605")

        for number in ["", "0701740605", "+", "+46 70 174", "+46701740605,,1#", "+4670174060;ext=5", "sms:+46701740605", "*21*+46701740605#", "+46701740605\n"] {
            XCTAssertEqual(PhoneNumber(number).callURL, nil, number)
        }
    }

    func test_text() {
        XCTAssertEqual(PhoneNumber("+46701740605").text, "070-174 06 05")
        // WHEN it is no Swedish mobile number, it stays as it is
        XCTAssertEqual(PhoneNumber("+4712345678").text, "+4712345678")
        XCTAssertEqual(PhoneNumber("some text").text, "some text")
    }

    func test_action_whenThereIsNothingToCallWith_shouldBeNil() {
        var called: [URL] = []
        let phone = PhoneNumber("+46701740605")

        // WHEN the device can call
        var testee = PhoneCaller(canCall: { true }, open: { called.append($0) })
        testee.action(for: phone)?()
        XCTAssertEqual(called.map(\.absoluteString), ["tel:+46701740605"])
        XCTAssertNil(testee.action(for: nil))
        XCTAssertNil(testee.action(for: PhoneNumber("some text")))

        // WHEN it cannot
        testee = PhoneCaller(canCall: { false }, open: { called.append($0) })
        XCTAssertNil(testee.action(for: phone))
        XCTAssertEqual(called.count, 1)
    }

    func test_wayToReception() {
        let phone = PhoneNumber("+46701740699")

        // WHEN the device can call
        var testee = PhoneCaller(canCall: { true }, open: { _ in })
        XCTAssertEqual(testee.way(toReception: phone, isOnlyWay: true), .button)
        XCTAssertEqual(testee.way(toReception: phone, isOnlyWay: false), .button)
        XCTAssertEqual(testee.way(toReception: nil, isOnlyWay: true), .words)
        XCTAssertEqual(testee.way(toReception: nil, isOnlyWay: false), .nothing)

        // WHEN it cannot
        testee = PhoneCaller(canCall: { false }, open: { _ in })
        XCTAssertEqual(testee.way(toReception: phone, isOnlyWay: true), .number)
        XCTAssertEqual(testee.way(toReception: phone, isOnlyWay: false), .number)
        XCTAssertEqual(testee.way(toReception: nil, isOnlyWay: false), .nothing)
    }

    // MARK: - Private helpers

    private func makeContact(name: String = "some name", relation: String? = nil) -> EmergencyContact {
        .init(order: 1, name: name, relation: relation, mobile: nil)
    }
}
