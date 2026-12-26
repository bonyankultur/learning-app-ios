//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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
import CoreData
import XCTest
import Combine
import CombineExt

class AddressbookRoleViewModelTests: CoreTestCase {
    private var mockInteractor: AddressbookInteractorMock!
    var testee: AddressbookRoleViewModel!

    private var selected = PassthroughRelay<Recipient>()
    private var selectedRecipients = CurrentValueSubject<[Recipient], Never>([])

    override func setUp() {
        super.setUp()
        mockInteractor = AddressbookInteractorMock(env: AppEnvironment())
        testee = AddressbookRoleViewModel(
            env: environment,
            router: environment.router,
            recipientContext: .init(course: Course.make()),
            interactor: mockInteractor,
            didSelectRecipient: selected,
            selectedRecipients: selectedRecipients
        )
    }

    func testInteractorStateMappedToViewModel() {
        XCTAssertEqual(testee.state, mockInteractor.state.value)
        XCTAssertEqual(testee.recipients.count, 5)
        XCTAssertEqual(testee.roles.count, 5)
        XCTAssertEqual(testee.roleRecipients["Teachers"]?.first?.displayName, "Recipient 1")
        XCTAssertEqual(testee.roleRecipients["Students"]?.first?.displayName, "Recipient 2")
        XCTAssertEqual(testee.roleRecipients["Course Designers"]?.first?.displayName, "Recipient 4")
        XCTAssertEqual(testee.roleRecipients["Teaching Assistants"]?[0].displayName, "Recipient 4")
        XCTAssertEqual(testee.roleRecipients["Teaching Assistants"]?[1].displayName, "Recipient 5")
    }

    func testListFiltering() {
        testee.searchText.value = ""
        XCTAssertEqual(testee.recipients.count, 5)
        testee.searchText.value = "Recipient"
        XCTAssertEqual(testee.recipients.count, 5)
        testee.searchText.value = "Recipient 1"
        XCTAssertEqual(testee.recipients.count, 1)
    }

    func testCancelButton() {
        let sourceView = UIViewController()
        testee.didTapDone.accept(WeakViewController(sourceView))
        XCTAssertNotNil(router.dismissed)
    }

    func testRoleSelection() {
        let sourceView = UIViewController()
        testee.didTapRole.send((roleName: "Students", recipients: testee.recipients, controller: WeakViewController(sourceView)))
        XCTAssertNotNil(router.showExpectation)
    }

    func testRefresh() async {
        XCTAssertFalse(mockInteractor.isRefreshCalled)
        await testee.refresh()
        XCTAssertTrue(mockInteractor.isRefreshCalled)
    }

    func testRolesViewVisible() {
        testee.searchText.value = ""
        XCTAssertTrue(testee.isRolesViewVisible)

        testee.searchText.value = "Test"
        XCTAssertFalse(testee.isRolesViewVisible)
    }

    func testAllRecipientButtonVisible() {
        testee.searchText.value = ""
        mockInteractor.canSelectAllRecipient.value = true
        XCTAssertTrue(testee.isAllRecipientButtonVisible)

        testee.searchText.value = "Test"
        XCTAssertFalse(testee.isAllRecipientButtonVisible)
    }

    func test_allRecipient_shouldBeWithoutTheSender() {
        XCTAssertEqual(currentSession.userID, "1")

        XCTAssertEqual(testee.allRecipient.ids, ["2", "3", "4", "5"])
        XCTAssertEqual(testee.recipients.count, 5)
    }

    func test_groups_shouldBeFoundByTheirName() {
        let group1 = Recipient(groupID: "7", name: "group 7", pupilIDs: ["2"])
        let group2 = Recipient(groupID: "8", name: "group 8", pupilIDs: ["2", "3"])
        let count = testee.listCount

        // WHEN
        mockInteractor.groups.send([group1, group2])
        // THEN
        XCTAssertEqual(testee.groups, [group1, group2])
        XCTAssertEqual(testee.listCount, count + 2)
        XCTAssertEqual(testee.countText(of: group1), "1 student")
        XCTAssertEqual(testee.countText(of: group2), "2 students")

        // WHEN
        testee.searchText.value = "Group 8"
        // THEN
        XCTAssertEqual(testee.groups, [group2])
        XCTAssertEqual(testee.recipients, [])
        XCTAssertEqual(testee.listCount, 1)
    }

    func testListCount() {
        let recipients: [SearchRecipient] = [
            .save(.make(id: "1", name: "T01", common_courses: ["Course 1": ["TeacherEnrollment"]]), filter: "", in: databaseClient),
            .save(.make(id: "2", name: "S01", common_courses: ["Course 1": ["StudentEnrollment"]]), filter: "", in: databaseClient),
            .save(.make(id: "3", name: "S02", common_courses: ["Course 1": ["StudentEnrollment"]]), filter: "", in: databaseClient),
            .save(.make(id: "4", name: "S03", common_courses: ["Course 1": ["StudentEnrollment"]]), filter: "", in: databaseClient),
            .save(.make(id: "5", name: "P01", common_courses: ["Course 1": ["ObserverEnrollment"]]), filter: "", in: databaseClient),
            .save(.make(id: "6", name: "P02", common_courses: ["Course 1": ["ObserverEnrollment"]]), filter: "", in: databaseClient)
        ]
        mockInteractor.recipients.value = recipients

        testee.searchText.value = ""
        mockInteractor.canSelectAllRecipient.value = true
        XCTAssertEqual(testee.listCount, 4)

        mockInteractor.canSelectAllRecipient.value = false
        XCTAssertEqual(testee.listCount, 3)

        testee.searchText.value = "0"
        XCTAssertEqual(testee.listCount, 6)

        testee.searchText.value = "S0"
        XCTAssertEqual(testee.listCount, 3)
    }
}

private class AddressbookInteractorMock: AddressbookInteractor {
    public var state = CurrentValueSubject<StoreState, Never>(.data)
    public var recipients: CurrentValueSubject<[SearchRecipient], Never>
    public var canSelectAllRecipient = CurrentValueSubject<Bool, Never>(false)
    let groups = CurrentValueSubject<[Recipient], Never>([])
    public private(set) var isRefreshCalled = false

    public init(env: AppEnvironment) {
        self.recipients = CurrentValueSubject<[SearchRecipient], Never>([
            .save(.make(id: "1", name: "Recipient 1", common_courses: ["Course 1": ["TeacherEnrollment"]]), filter: "", in: env.database.viewContext),
            .save(.make(id: "2", name: "Recipient 2", common_courses: ["Course 1": ["StudentEnrollment"]]), filter: "", in: env.database.viewContext),
            .save(.make(id: "3", name: "Recipient 3", common_courses: ["Course 1": ["ObserverEnrollment"]]), filter: "", in: env.database.viewContext),
            .save(.make(id: "4", name: "Recipient 4", common_courses: ["Course 1": ["TaEnrollment", "DesignerEnrollment"]]), filter: "", in: env.database.viewContext),
            .save(.make(id: "5", name: "Recipient 5", common_courses: ["Course 1": ["TaEnrollment"]]), filter: "", in: env.database.viewContext)
        ])
    }

    func refresh() -> Future<Void, Never> {
        isRefreshCalled = true
        return Future<Void, Never> { promise in
            promise(.success(()))
        }
    }
}
