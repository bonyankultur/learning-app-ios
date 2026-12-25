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

final class LoginSessionChildViewTests: XCTestCase {

    func test_childView_shouldUseTheKeyOfTheParent() {
        let parent = LoginSession.make(accessToken: "some token", userID: "7")

        let testee = parent.childView(of: .make(id: "42"))

        XCTAssertEqual(testee.isChildView, true)
        XCTAssertEqual(testee.accessToken, "some token")
        XCTAssertEqual(testee.actAsUserID, "42")
        XCTAssertEqual(testee.original(in: [testee, parent]), parent)
        XCTAssertEqual(testee.original(in: [testee]), nil)
    }

    func test_original_whenServerHasPort_shouldFindTheParent() throws {
        let baseURL = try XCTUnwrap(URL(string: "https://school.example.com:8443"))
        let parent = LoginSession.make(baseURL: baseURL, userID: "7")

        let testee = parent.childView(of: .make(id: "42"))

        XCTAssertEqual(testee.originalBaseURL, baseURL)
        XCTAssertEqual(testee.original(in: [testee, parent]), parent)
    }

    func test_removeSavedChildViews_shouldKeepOtherLogins() {
        LoginSession.clearAll()
        defer { LoginSession.clearAll() }
        let parent = LoginSession.make(userID: "7")
        let otherParent = LoginSession.make(userID: "8")
        let otherChildView = otherParent.childView(of: .make(id: "42"))
        [parent, parent.childView(of: .make(id: "42")), otherParent, otherChildView].forEach { LoginSession.add($0) }

        parent.removeSavedChildViews()

        XCTAssertEqual(LoginSession.sessions, [parent, otherParent, otherChildView])
    }

    // MARK: - Messages

    func test_canOpenPage_whenItIsChildView_shouldBeFalseOnlyForNewMessages() {
        let testee = LoginSession.make(userID: "7").childView(of: .make(id: "42"))

        XCTAssertEqual(testee.canWriteMessages, false)
        for path in ["/conversations/compose", "/conversations/compose?a=b", "/conversations/new_message", "/conversations/settings"] {
            XCTAssertEqual(testee.canOpenPage(at: path), false, path)
        }
        for path in ["", "/", "/courses/1/conversations", "/conversations", "/conversations?a=b", "/conversations/1", "/inbox", "/api/v1/conversations/7"] {
            XCTAssertEqual(testee.canOpenPage(at: path), true, path)
        }
    }

    func test_canOpenPage_whenPersonHasOwnLogin_shouldBeTrue() {
        let testee = LoginSession.make(userID: "42")

        XCTAssertEqual(testee.canWriteMessages, true)
        XCTAssertEqual(testee.canOpenPage(at: "/conversations/1"), true)
        XCTAssertEqual(testee.canOpenPage(at: "/conversations/compose"), true)
    }

    func test_isChildView_whenNobodyActs_shouldBeFalse() {
        XCTAssertEqual(LoginSession.make().isChildView, false)
        XCTAssertEqual(LoginSession.make().original(in: [.make()]), nil)
    }
}
