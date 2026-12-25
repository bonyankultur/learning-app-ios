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

final class FamilyAnswerTests: CoreTestCase {

    private static let testData = (
        me: "7",
        teacher: "10",
        assistant: "11",
        pupil: "20",
        pupil2: "21",
        guardian: "30",
        guardian2: "31"
    )
    private lazy var testData = Self.testData

    // MARK: - Teacher

    func test_receivers_ofATeacher_shouldBeTheWholeFamily() {
        let family = [testData.assistant: "TaEnrollment", testData.pupil: "StudentEnrollment", testData.guardian: "ObserverEnrollment"]

        XCTAssertEqual(receivers(reader: .teacher, people: family, writer: testData.pupil), [testData.assistant, testData.pupil, testData.guardian])
        // The teacher writes once more
        XCTAssertEqual(receivers(reader: .teacher, people: family, writer: testData.me), [testData.assistant, testData.pupil, testData.guardian])
    }

    func test_guardiansToCheck_whenAGuardianHasNotReachedTheOtherOne() {
        let family = [testData.pupil: "StudentEnrollment", testData.guardian: "ObserverEnrollment", testData.guardian2: "ObserverEnrollment"]

        // WHEN the app of the guardian has left the other one out
        var testee = makeAnswer(reader: .teacher, people: family, writer: testData.guardian, gotIt: [testData.me, testData.pupil])
        // THEN this one can also belong to another family
        XCTAssertEqual(testee?.receivers.map(\.id), [testData.pupil, testData.guardian])
        XCTAssertEqual(testee?.guardiansToCheck.map(\.id), [testData.guardian2])
        XCTAssertEqual(testee?.pupilID, testData.pupil)
        XCTAssertEqual(testee?.course, .course("42"))

        // WHEN the pupil, who sees all of them, has left one out
        testee = makeAnswer(reader: .teacher, people: family, writer: testData.pupil, gotIt: [testData.me, testData.guardian])
        // THEN
        XCTAssertEqual(testee?.receivers.map(\.id), [testData.pupil, testData.guardian])
        XCTAssertEqual(testee?.guardiansToCheck.isEmpty, true)
    }

    func test_receivers_whenTheMessageWasForTheTeacherAlone_shouldBeAsAlways() {
        let family = [testData.pupil: "StudentEnrollment", testData.guardian: "ObserverEnrollment"]

        XCTAssertNil(receivers(reader: .teacher, people: family, writer: testData.guardian, gotIt: [testData.me]))
    }

    func test_receivers_whenItIsNotOneFamily_shouldBeAsAlways() {
        // Two pupils
        XCTAssertNil(receivers(
            reader: .teacher,
            people: [testData.pupil: "StudentEnrollment", testData.pupil2: "StudentEnrollment", testData.guardian: "ObserverEnrollment"],
            writer: testData.pupil
        ))
        // No guardian
        XCTAssertNil(receivers(
            reader: .teacher,
            people: [testData.pupil: "StudentEnrollment", testData.assistant: "TaEnrollment"],
            writer: testData.pupil
        ))
        // Somebody who has left the course
        XCTAssertNil(receivers(
            reader: .teacher,
            people: [testData.pupil: "StudentEnrollment", testData.guardian: "ObserverEnrollment", testData.guardian2: nil],
            writer: testData.pupil
        ))
    }

    func test_receivers_whenTheConversationBelongsToAnotherCourse_shouldBeAsAlways() {
        let family = [testData.pupil: "StudentEnrollment", testData.guardian: "ObserverEnrollment"]

        for context in ["course_43", "group_42", nil] {
            XCTAssertNil(receivers(reader: .teacher, people: family, writer: testData.pupil, context: context))
        }
    }

    // MARK: - Pupil

    func test_receivers_ofAPupil() {
        // WHEN the teacher has written to the family
        // THEN
        XCTAssertEqual(
            receivers(
                reader: .student,
                people: [testData.teacher: "TeacherEnrollment", testData.guardian: "ObserverEnrollment", testData.guardian2: "ObserverEnrollment"],
                writer: testData.teacher
            ),
            [testData.teacher, testData.guardian, testData.guardian2]
        )

        // WHEN there is another pupil, whom Canvas can also show without a role
        for role in ["StudentEnrollment", nil] {
            // THEN
            XCTAssertNil(receivers(
                reader: .student,
                people: [testData.teacher: "TeacherEnrollment", testData.guardian: "ObserverEnrollment", testData.pupil2: role],
                writer: testData.teacher
            ))
        }
    }

    // MARK: - Guardian

    func test_receivers_ofAGuardian_shouldLeaveOutWhoIsNotKnown() {
        let family = [testData.teacher: "TeacherEnrollment", testData.pupil: "StudentEnrollment", testData.guardian2: nil]

        XCTAssertEqual(receivers(reader: .parent, people: family, writer: testData.teacher), [testData.teacher, testData.pupil])
        // The writer always gets the answer
        XCTAssertEqual(
            receivers(reader: .parent, people: family, writer: testData.guardian2),
            [testData.teacher, testData.pupil, testData.guardian2]
        )
    }

    func test_receivers_ofAGuardian_whenManyAreNotKnown_shouldBeAsAlways() {
        XCTAssertNil(receivers(
            reader: .parent,
            people: [testData.teacher: "TeacherEnrollment", testData.pupil: "StudentEnrollment", "41": nil, "42": nil, "43": nil, "44": nil],
            writer: testData.teacher
        ))
    }

    func test_receivers_ofAGuardian_whenTheTeacherHasWrittenToThemAlone_shouldBeAsAlways() {
        XCTAssertNil(receivers(
            reader: .parent,
            people: [testData.teacher: "TeacherEnrollment", testData.pupil: "StudentEnrollment"],
            writer: testData.teacher,
            gotIt: [testData.me]
        ))
    }

    // MARK: - Private helpers

    /// - parameters:
    ///   - people: The role by the ID. Nil if Canvas does not tell it.
    ///   - gotIt: Everybody if it is nil.
    private func receivers(
        reader: AppEnvironment.App,
        people: [String: String?],
        writer: String,
        gotIt: [String]? = nil,
        context: String? = "course_42"
    ) -> [String]? {
        makeAnswer(reader: reader, people: people, writer: writer, gotIt: gotIt, context: context)?.receivers.map(\.id)
    }

    private func makeAnswer(
        reader: AppEnvironment.App,
        people: [String: String?],
        writer: String,
        gotIt: [String]? = nil,
        context: String? = "course_42"
    ) -> FamilyAnswer? {
        let ids = people.keys.sorted()
        let conversation = Conversation.make(from: .make(
            participants: ids.map { id in
                .make(id: id, common_courses: (people[id] ?? nil).map { ["42": [$0]] } ?? [:])
            } + [.make(id: testData.me, common_courses: [:])],
            audience: ids,
            context_code: context,
            messages: [.make(author_id: writer, participating_user_ids: (gotIt ?? ids + [testData.me]).map { ID($0) })]
        ))
        return FamilyAnswer(to: conversation.messages.first, in: conversation, reader: reader)
    }
}
