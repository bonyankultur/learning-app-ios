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
import XCTest

final class AnswerReachTests: CoreTestCase {

    private static let testData = (
        teacher: "10",
        pupil1: "20",
        pupil2: "21",
        guardian1: "30",
        guardian2: "31",
        twoFamilies: ["10": "TeacherEnrollment", "20": "StudentEnrollment", "21": "StudentEnrollment", "30": "ObserverEnrollment", "31": "ObserverEnrollment"]
    )
    private lazy var testData = Self.testData

    // MARK: - Families

    func test_text_withTwoFamilies() {
        let testee = makeReach(testData.twoFamilies, guardians: .known([testData.pupil1: [testData.guardian1], testData.pupil2: [testData.guardian2]]))

        XCTAssertEqual(text(testee, ["10", "20", "21", "30", "31"]), "The answer goes to 2 families, 5 people.")
        // A guardian without the child is a family too
        XCTAssertEqual(text(testee, ["20", "30", "31"]), "The answer goes to 2 families, 3 people.")
        XCTAssertNil(text(testee, ["10", "20", "30"]))
        XCTAssertNil(text(testee, ["10"]))
    }

    func test_text_withBrothersAndSisters_shouldBeOneFamily() {
        let testee = makeReach(testData.twoFamilies, guardians: .known([
            testData.pupil1: [testData.guardian1],
            testData.pupil2: [testData.guardian1, testData.guardian2]
        ]))

        XCTAssertNil(text(testee, ["10", "20", "21", "30", "31"]))
        // Also if the guardian of both is not in it
        XCTAssertNil(text(testee, ["20", "21"]))
    }

    func test_text_withSomebodyWhoBelongsToNobody_shouldNotCountFamilies() {
        // The guardian 31 has no child in this conversation
        let people = ["20": "StudentEnrollment", "30": "ObserverEnrollment", "31": "ObserverEnrollment"]
        let testee = makeReach(people, guardians: .known([testData.pupil1: [testData.guardian1]]))

        XCTAssertEqual(text(testee, ["20", "30", "31"]), "The answer goes to 3 people.")
        XCTAssertNil(text(testee, ["20", "30"]))
        // Somebody from outside the conversation
        XCTAssertEqual(text(testee, ["20", "42"]), "The answer goes to 2 people.")
    }

    // MARK: - Without an answer of the server

    func test_text_whenTheGuardiansAreNotThereYet() {
        // WHEN there are two pupils
        var testee = makeReach(testData.twoFamilies)
        // THEN
        XCTAssertEqual(text(testee, ["10", "20", "21", "30", "31"]), "The answer goes to 5 people.")

        // WHEN it looks as one family
        testee = makeReach(["10": "TeacherEnrollment", "20": "StudentEnrollment", "30": "ObserverEnrollment"])
        // THEN
        XCTAssertNil(text(testee, ["10", "20", "30"]))

        // WHEN the server does not answer
        testee.guardians = .notKnown
        // THEN
        XCTAssertEqual(text(testee, ["10", "20", "30"]), "The answer goes to 3 people.")
    }

    func test_init_shouldAskOnlyIfThereIsAQuestion() {
        XCTAssertEqual(isLoading(makeReach(testData.twoFamilies)), true)
        XCTAssertEqual(isLoading(makeReach(["10": "TeacherEnrollment", "20": "StudentEnrollment"])), false)
        XCTAssertEqual(isLoading(makeReach(["30": "ObserverEnrollment", "31": "ObserverEnrollment"])), false)
        XCTAssertEqual(isLoading(makeReach(testData.twoFamilies, context: "group_42")), false)
    }

    func test_text_withoutACourse_shouldNotCountTeachers() {
        let testee = makeReach(["10": "TeacherEnrollment", "11": "TaEnrollment"], context: nil)

        XCTAssertNil(text(testee, ["10", "11"]))
    }

    // MARK: - Private helpers

    private func text(_ testee: AnswerReach, _ receiverIDs: Set<String>) -> String? {
        switch testee.count(ofReceivers: receiverIDs) {
        case .oneFamily: nil
        case .notKnown: AnswerReach.text(receiverIDs.count)
        case .families(let count): "The answer goes to \(count) families, \(receiverIDs.count) people."
        }
    }

    private func isLoading(_ testee: AnswerReach) -> Bool {
        if case .loading = testee.guardians { true } else { false }
    }

    private func makeReach(_ people: [String: String], guardians: AnswerReach.Guardians? = nil, context: String? = "course_42") -> AnswerReach {
        let conversation = Conversation.make(from: .make(
            participants: people.map { .make(id: $0.key, common_courses: ["42": [$0.value]]) },
            audience: Array(people.keys),
            context_code: context,
            messages: []
        ))
        var testee = AnswerReach(of: conversation)
        if let guardians { testee.guardians = guardians }
        return testee
    }
}
