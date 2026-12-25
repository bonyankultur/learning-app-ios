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

final class LogoutInteractorTests: CoreTestCase {

    private enum Step {
        case push
        case newKey
        case login
    }

    private static let testData = (
        session: LoginSession.make(
            accessToken: "old key",
            refreshToken: "some refresh token",
            userID: "7",
            clientID: "some id",
            clientSecret: "some secret"
        ),
        pushToken: Data([42])
    )
    private lazy var testData = Self.testData

    private var testee: LogoutInteractor!
    private var steps: [Step] = []

    override func setUp() {
        super.setUp()
        steps = []
        testee = .init(session: testData.session)
    }

    override func tearDown() {
        testee = nil
        steps = []
        super.tearDown()
    }

    func test_logout_shouldEndPushBeforeTheKey() {
        mockServer(validKey: "old key")

        testee.logout(pushToken: testData.pushToken)

        XCTAssertEqual(steps, [.push, .login])
    }

    func test_logout_whenPersonNeverHadPush_shouldEndTheKey() {
        mockServer(validKey: "old key", pushStatus: 404)

        testee.logout(pushToken: testData.pushToken)

        XCTAssertEqual(steps, [.push, .login])
    }

    func test_logout_whenPhoneHasNoPushToken_shouldEndOnlyTheKey() {
        mockServer(validKey: "old key")

        testee.logout(pushToken: nil)

        XCTAssertEqual(steps, [.login])
    }

    func test_logout_whenKeyIsOld_shouldGetNewKeyFirst() {
        mockServer(validKey: "new key", newKey: "new key")

        testee.logout(pushToken: testData.pushToken)

        XCTAssertEqual(steps, [.newKey, .push, .login])
    }

    func test_logout_whenLoginHasEndedOnTheServer_shouldStopWithoutLoginPage() {
        mockServer(validKey: "new key", newKey: nil)

        testee.logout(pushToken: testData.pushToken)

        XCTAssertEqual(steps, [.newKey])
        XCTAssertEqual(router.presented, nil)
    }

    // MARK: - Private helpers

    /// Writes down only the steps that the server accepts, and each question for a new key.
    private func mockServer(validKey: String, newKey: String? = nil, pushStatus: Int = 200) {
        let api = API(testData.session)
        let answer = { [weak self] (request: URLRequest, step: Step, status: Int) -> URLResponse? in
            let isValid = request.value(forHTTPHeaderField: HttpHeader.authorization) == "Bearer \(validKey)"
            if isValid { self?.steps.append(step) }
            return HTTPURLResponse(url: api.baseURL, statusCode: isValid ? status : 401, httpVersion: nil, headerFields: nil)
        }
        api.mock(DeletePushChannelRequest(pushToken: testData.pushToken)) { (nil, answer($0, .push, pushStatus), nil) }
        api.mock(DeleteLoginOAuthRequest()) { (nil, answer($0, .login, 200), nil) }

        let client = APIVerifyClient(authorized: true, base_url: api.baseURL, client_id: "some id", client_secret: "some secret")
        api.mock(PostLoginOAuthRequest(client: client, refreshToken: "some refresh token")) { [weak self] _ in
            self?.steps.append(.newKey)
            guard let newKey else { return (nil, nil, NSError.internalError()) }
            return (.make(accessToken: newKey), nil, nil)
        }
    }
}
