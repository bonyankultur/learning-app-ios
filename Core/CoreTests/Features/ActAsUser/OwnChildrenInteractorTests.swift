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
import Combine
import TestsFoundation
import XCTest

final class OwnChildrenInteractorTests: CoreTestCase {

    private static let testData = (
        childID1: "7",
        childID2: "42",
        childName1: "child 1",
        childName2: "child 2"
    )
    private lazy var testData = Self.testData

    private var subscriptions: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        subscriptions = []
        let children = [
            APIUser.make(id: ID(testData.childID1), name: testData.childName1),
            APIUser.make(id: ID(testData.childID2), name: testData.childName2)
        ]
        // A child is linked once for each course.
        api.mock(GetObservedStudents(observerID: "").request, value: (children + children).map {
            .make(type: "ObserverEnrollment", observed_user: $0)
        })
    }

    override func tearDown() {
        subscriptions = nil
        super.tearDown()
    }

    func test_children_shouldBeOnlyThoseThatTheServerOpens() {
        mockAnswer(asChild: testData.childID1, value: .make(id: ID(testData.childID1), name: testData.childName1))
        mockAnswer(asChild: testData.childID2, error: NSError.instructureError("some error"))

        let children = load()

        XCTAssertEqual(children?.map(\.userID), [testData.childID1])
        XCTAssertEqual(children?.first?.actAsUserID, testData.childID1)
        XCTAssertEqual(children?.first?.originalUserID, currentSession.userID)
        XCTAssertEqual(children?.first?.accessToken, currentSession.accessToken)
    }

    func test_children_whenServerAnswersAsAnotherPerson_shouldBeEmpty() {
        mockAnswer(asChild: testData.childID1, value: .make(id: ID(currentSession.userID)))
        mockAnswer(asChild: testData.childID2, value: .make(id: ID(testData.childID1)))

        XCTAssertEqual(load(), [])
    }

    // MARK: - Private helpers

    private func load() -> [LoginSession]? {
        var result: [LoginSession]?
        OwnChildrenInteractor(api: api)
            .children()
            .sink { result = $0 }
            .store(in: &subscriptions)
        drainMainQueue()
        return result
    }

    private func mockAnswer(asChild id: String, value: APIUser? = nil, error: Error? = nil) {
        API(currentSession.childView(of: .make(id: ID(id)))).mock(GetUserRequest(userID: "self"), value: value, error: error)
    }
}
