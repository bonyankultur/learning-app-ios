//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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
import TestsFoundation

class GetAccountHelpLinksTests: CoreTestCase {

    private static let testData = (
        url: URL(string: "https://some.domain.com/help"),
        placeholder: ""
    )
    private lazy var testData = Self.testData

    func testGetAccountHelpLinks() {
        XCTAssertEqual(GetAccountHelpLinks(for: .student).request.path, "accounts/self/help_links")
    }

    func test_write_whenTheSchoolHasNoOwnLink_shouldSaveNothing() {
        let answers: [APIHelpLinks] = [
            .make(),
            .make(custom_help_links: [.instructorQuestion, .searchGuides, .reportProblem]),
            .make(custom_help_links: [.make(id: "some id", type: "default", url: testData.url)]),
            .make(custom_help_links: [.make(id: "some id", type: "custom", url: URL(string: "https://community.instructure.com/en"))]),
            .make(custom_help_links: [.make(id: "some id", url: URL(string: "https://CANVASLMS.com"))]),
            .make(custom_help_links: [.make(id: nil, text: nil, subtext: nil, url: nil)])
        ]

        for answer in answers {
            GetAccountHelpLinks(for: .student).write(response: answer, urlResponse: nil, to: databaseClient)
            XCTAssertEqual((databaseClient.fetch() as [HelpLink]).count, 0)
        }
    }

    func test_write_whenTheSchoolHasAnOwnLink_shouldLeaveOutThoseOfTheServer() {
        GetAccountHelpLinks(for: .student).write(response: .make(custom_help_links: [
            .searchGuides,
            .make(id: "link1", text: "some help", type: "custom", available_to: [.user], url: testData.url),
            .instructorQuestion,
            .reportProblem
        ]), urlResponse: nil, to: databaseClient)

        let links: [HelpLink] = databaseClient.fetch(scope: GetAccountHelpLinks(for: .student).scope)
        XCTAssertEqual(links.map(\.id), ["help", "link1", "instructor_question"])
        XCTAssertEqual(SideMenuBottomSection.shown(Array(links.dropFirst()), for: nil).map(\.id), ["link1", "instructor_question"])
    }

    func test_shown_whenThePhoneStillHasTheLinksOfTheServer_shouldBeEmpty() {
        let guides: HelpLink = databaseClient.insert()
        guides.id = "search_the_canvas_guides"
        guides.text = "some guides"
        guides.url = URL(string: "https://community.instructure.com/en/all-guides")
        let question: HelpLink = databaseClient.insert()
        question.id = "instructor_question"
        question.text = "some question"
        question.url = URL(string: "#teacher_feedback")

        XCTAssertEqual(SideMenuBottomSection.shown([guides, question], for: nil), [])
    }

    func testWriteEmpty() {
        GetAccountHelpLinks(for: .student).write(response: nil, urlResponse: nil, to: databaseClient)
        let links: [HelpLink] = databaseClient.fetch(GetAccountHelpLinks(for: .student).scope.predicate)
        XCTAssertEqual(links.count, 0)
    }

    func testWriteCustom() {
        GetAccountHelpLinks(for: .student).write(response: .make(custom_help_links: [
            .instructorQuestion,
            .make(id: "1", text: "Parent", subtext: nil, available_to: [.observer], url: testData.url),
            .make(id: "2", text: "Teacher", subtext: nil, available_to: [.teacher], url: testData.url),
            .make(id: "3", text: "Student", subtext: nil, available_to: [.student], url: testData.url)
        ]), urlResponse: nil, to: databaseClient)

        let observer: [HelpLink] = databaseClient.fetch(scope: GetAccountHelpLinks(for: .observer).scope)
        XCTAssertEqual(observer.count, 2)
        XCTAssertEqual(observer[0].text, "Help")
        XCTAssertEqual(observer[1].text, "Parent")
        XCTAssertEqual(observer[1].availableTo, [.observer])
        let teacher: [HelpLink] = databaseClient.fetch(scope: GetAccountHelpLinks(for: .teacher).scope)
        XCTAssertEqual(teacher.count, 2)
        XCTAssertEqual(teacher[0].text, "Help")
        XCTAssertEqual(teacher[1].text, "Teacher")
        XCTAssertEqual(teacher[1].availableTo, [.teacher])
        let student: [HelpLink] = databaseClient.fetch(scope: GetAccountHelpLinks(for: .student).scope)
        XCTAssertEqual(student.count, 3)
        XCTAssertEqual(student[0].text, "Help")
        XCTAssertEqual(student[1].text, "Ask Your Instructor a Question")
        XCTAssertEqual(student[2].text, "Student")
        XCTAssertEqual(student[2].availableTo, [.student])
    }

    func testAvailableTo() {
        GetAccountHelpLinks(for: .student).write(response: .make(custom_help_links: [
            .make(id: "1", text: "Parent", subtext: nil, available_to: [.observer, .unenrolled], url: testData.url),
            .make(id: "2", text: "Teacher", subtext: nil, available_to: [.teacher, .unenrolled], url: testData.url),
            .make(id: "3", text: "Student", subtext: nil, available_to: [.student, .unenrolled], url: testData.url)
        ]), urlResponse: nil, to: databaseClient)

        let observer: [HelpLink] = databaseClient.fetch(scope: GetAccountHelpLinks(for: .observer).scope)
        XCTAssertEqual(observer.count, 2)
        let teacher: [HelpLink] = databaseClient.fetch(scope: GetAccountHelpLinks(for: .teacher).scope)
        XCTAssertEqual(teacher.count, 2)
        let student: [HelpLink] = databaseClient.fetch(scope: GetAccountHelpLinks(for: .student).scope)
        XCTAssertEqual(student.count, 2)
    }
}
