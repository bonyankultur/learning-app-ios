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

import Combine
@testable import Core
import TestsFoundation
import XCTest

final class GroupReceiversInteractorLiveTests: CoreTestCase {

    private static let testData = (
        course: Context.course("42"),
        name1: "group 1",
        name2: "group 2"
    )
    private lazy var testData = Self.testData

    private var testee: GroupReceiversInteractorLive!

    override func setUp() {
        super.setUp()
        environment.app = .teacher
        testee = .init(env: environment)
        mockPeople()
        mockPermission(true)
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    func test_groups_shouldHaveOnlyThePupilsOfTheCourse() {
        // The teacher 9 is in the group too, and 8 is not in the course any more
        mockGroups([.make(id: "7", name: testData.name1, members_count: 4)])
        mockMembers(["2", "3", "9", "8"], ofGroup: "7")

        XCTAssertFirstValue(testee.groups(in: testData.course)) { [testData] groups in
            XCTAssertEqual(groups.map(\.groupID), ["7"])
            XCTAssertEqual(groups.map(\.displayName), [testData.name1])
            XCTAssertEqual(groups.map(\.ids), [["2", "3"]])
        }
    }

    func test_groups_shouldBeInTheOrderOfTheirNames() {
        mockGroups([.make(id: "7", name: testData.name2), .make(id: "8", name: testData.name1)])
        mockMembers(["2"], ofGroup: "7")
        mockMembers(["3"], ofGroup: "8")

        XCTAssertFirstValue(testee.groups(in: testData.course)) { [testData] groups in
            XCTAssertEqual(groups.map(\.displayName), [testData.name1, testData.name2])
        }
    }

    func test_groups_shouldLeaveOutThoseWithoutPupils() {
        mockGroups([
            .make(id: "5", members_count: 0),
            .make(id: "6", concluded: true),
            .make(id: "7"),
            .make(id: "8")
        ])
        mockMembers(["2"], ofGroup: "5")
        mockMembers(["2"], ofGroup: "6")
        mockMembers(["9"], ofGroup: "7")
        mockMembers(["2"], ofGroup: "8")

        XCTAssertFirstValue(testee.groups(in: testData.course)) { groups in
            XCTAssertEqual(groups.map(\.groupID), ["8"])
        }
    }

    func test_groups_whenOneCannotBeRead_shouldHaveTheOthers() {
        mockGroups([.make(id: "7"), .make(id: "8")])
        api.mock(GetGroupUsersRequest(groupID: "7", isActiveOnly: true), error: URLError(.timedOut))
        mockMembers(["2"], ofGroup: "8")

        XCTAssertFirstValue(testee.groups(in: testData.course)) { groups in
            XCTAssertEqual(groups.map(\.groupID), ["8"])
        }
    }

    func test_groups_whenTheListCannotBeRead_shouldBeEmpty() {
        api.mock(GetGroupsRequest(context: testData.course, include: []), error: URLError(.timedOut))

        XCTAssertFirstValue(testee.groups(in: testData.course)) { groups in
            XCTAssertEqual(groups, [])
        }
    }

    func test_groups_whenThePersonIsNoTeacherOfTheCourse_shouldBeEmpty() {
        mockGroups([.make(id: "7")])
        mockMembers(["2"], ofGroup: "7")

        // WHEN a teacher is a pupil in this course
        mockPermission(false)
        // THEN
        XCTAssertFirstValue(testee.groups(in: testData.course)) { XCTAssertEqual($0, []) }

        // WHEN the person has another role
        mockPermission(true)
        for app in [AppEnvironment.App.student, .parent] {
            environment.app = app
            // THEN
            XCTAssertFirstValue(testee.groups(in: testData.course)) { XCTAssertEqual($0, []) }
        }
    }

    func test_groups_withoutACourse_shouldBeEmpty() {
        XCTAssertFirstValue(testee.groups(in: nil)) { XCTAssertEqual($0, []) }
        XCTAssertFirstValue(testee.groups(in: .group("7"))) { XCTAssertEqual($0, []) }
    }

    // MARK: - Private helpers

    private func mockPeople() {
        api.mock(GetSearchRecipients(context: testData.course), value: [
            .make(id: "2", common_courses: ["42": ["StudentEnrollment"]]),
            .make(id: "3", common_courses: ["42": ["StudentEnrollment"]]),
            .make(id: "9", common_courses: ["42": ["TeacherEnrollment"]])
        ])
    }

    private func mockPermission(_ isTeacher: Bool) {
        api.mock(GetContextPermissions(context: testData.course, permissions: [.sendMessagesAll]), value: .make(send_messages_all: isTeacher))
    }

    private func mockGroups(_ groups: [APIGroup]) {
        api.mock(GetGroupsRequest(context: testData.course, include: []), value: groups)
    }

    private func mockMembers(_ ids: [String], ofGroup groupID: String) {
        api.mock(GetGroupUsersRequest(groupID: groupID, isActiveOnly: true), value: ids.map { .make(id: ID($0)) })
    }
}
