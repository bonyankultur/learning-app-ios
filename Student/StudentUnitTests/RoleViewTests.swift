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
@testable import Student
import TestsFoundation
import XCTest

final class RoleViewTests: StudentTestCase {

    private var testee: RoleView!

    override func setUp() {
        super.setUp()
        testee = .init(environment: env)
    }

    override func tearDown() {
        testee = nil
        super.tearDown()
    }

    func test_makeRootViewController_shouldSetRoleAndItsRoutes() {
        // WHEN
        XCTAssertNotNil(testee.makeRootViewController(for: .teacher))
        let teacherRouter = env.router
        // THEN
        XCTAssertEqual(env.app, .teacher)
        XCTAssertEqual(teacherRouter === academicRouter, false)

        // WHEN
        XCTAssertNotNil(testee.makeRootViewController(for: .parent))
        // THEN
        XCTAssertEqual(env.app, .parent)
        XCTAssertEqual(env.router === academicRouter, false)
        XCTAssertEqual(env.router === teacherRouter, false)

        // WHEN
        XCTAssertNil(testee.makeRootViewController(for: .student))
        // THEN
        XCTAssertEqual(env.app, .student)
        XCTAssertEqual(env.router === academicRouter, true)
    }

    func test_reset_shouldLeaveNothingOfTheLastPerson() {
        testee.apply(.teacher)
        env.k5.userDidLogin(isK5Account: true)

        testee.reset()

        XCTAssertEqual(env.app, .student)
        XCTAssertEqual(env.router === academicRouter, true)
        XCTAssertEqual(env.k5.isK5Account, false)
    }
}
