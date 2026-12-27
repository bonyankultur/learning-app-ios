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

final class AppRoleTests: CoreTestCase {

    // MARK: - Rule

    func test_init_shouldChooseTheViewWithTheMostWork() {
        XCTAssertEqual(AppRole(enrollmentTypes: ["ObserverEnrollment", "TeacherEnrollment"]), .teacher)
        XCTAssertEqual(AppRole(enrollmentTypes: ["StudentEnrollment", "TaEnrollment"]), .teacher)
        XCTAssertEqual(AppRole(enrollmentTypes: ["ObserverEnrollment"]), .parent)
        XCTAssertEqual(AppRole(enrollmentTypes: ["ObserverEnrollment", "StudentEnrollment"]), .student)
        XCTAssertEqual(AppRole(enrollmentTypes: []), .student)
    }

    // MARK: - Who gets a view

    func test_hasView_shouldBeTrueForAll() {
        for role in [AppRole.student, .teacher, .parent] {
            XCTAssertEqual(role.hasView, true, role.rawValue)
        }
    }

    func test_hasView_whenOnlyTeachersHaveALogin_shouldBeTrueForEachPersonWhoTeaches() {
        useSchool(["pupils": false])

        for types in [["TeacherEnrollment"], ["TaEnrollment"], ["DesignerEnrollment"], ["ObserverEnrollment", "StudentEnrollment", "TeacherEnrollment"]] {
            XCTAssertEqual(AppRole(enrollmentTypes: types).hasView, true, "\(types)")
        }
        for types in [[], ["StudentEnrollment"], ["ObserverEnrollment"]] {
            XCTAssertEqual(AppRole(enrollmentTypes: types).hasView, false, "\(types)")
        }
    }

    // MARK: - Answer of the server

    func test_ofCurrentUser_shouldSaveTheRole() {
        api.mock(GetOwnEnrollmentTypesRequest(), value: [.init(type: "TeacherEnrollment")])

        XCTAssertSingleOutputEquals(AppRole.ofCurrentUser(env: environment), .teacher)
        XCTAssertEqual(environment.userDefaults?.appRole, .teacher)
    }

    func test_ofCurrentUser_whenRoleHasChanged_shouldUseTheNewOne() {
        environment.userDefaults?.appRole = .teacher
        api.mock(GetOwnEnrollmentTypesRequest(), value: [.init(type: "ObserverEnrollment")])

        XCTAssertSingleOutputEquals(AppRole.ofCurrentUser(env: environment), .parent)
        XCTAssertEqual(environment.userDefaults?.appRole, .parent)
    }

    func test_ofCurrentUser_whenAnswerHasMorePages_shouldReadAllOfThem() {
        api.mock(GetOwnEnrollmentTypesRequest(), value: [.init(type: "ObserverEnrollment")], response: HTTPURLResponse(next: "/2"))
        api.mock(GetNextRequest<[APIEnrollmentType]>(path: "/2"), value: [.init(type: "TeacherEnrollment")])

        XCTAssertSingleOutputEquals(AppRole.ofCurrentUser(env: environment), .teacher)
    }

    // MARK: - No answer

    func test_ofCurrentUser_whenRequestFails_shouldUseSavedRole() {
        environment.userDefaults?.appRole = .teacher
        api.mock(GetOwnEnrollmentTypesRequest(), error: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))

        XCTAssertSingleOutputEquals(AppRole.ofCurrentUser(env: environment), .teacher)
    }

    func test_ofCurrentUser_whenRequestFailsAndTheSavedRoleHasNoView_shouldFail() {
        useSchool(["pupils": false])
        api.mock(GetOwnEnrollmentTypesRequest(), error: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))

        // WHEN the teacher had no class at the last start
        environment.userDefaults?.appRole = .student
        // THEN
        XCTAssertFailure(AppRole.ofCurrentUser(env: environment))

        // WHEN
        environment.userDefaults?.appRole = .teacher
        // THEN
        XCTAssertSingleOutputEquals(AppRole.ofCurrentUser(env: environment), .teacher)
    }

    func test_ofCurrentUser_whenRequestFailsAndNoRoleIsSaved_shouldFail() {
        environment.userDefaults?.appRole = nil
        api.mock(GetOwnEnrollmentTypesRequest(), error: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))

        XCTAssertFailure(AppRole.ofCurrentUser(env: environment))
    }

    func test_ofCurrentUser_whenServerRefusesTheLogin_shouldFail() {
        environment.userDefaults?.appRole = .teacher
        api.mock(GetOwnEnrollmentTypesRequest(), error: APIError.unauthorized(localizedMessage: "some message"))

        XCTAssertFailure(AppRole.ofCurrentUser(env: environment))
    }
}
