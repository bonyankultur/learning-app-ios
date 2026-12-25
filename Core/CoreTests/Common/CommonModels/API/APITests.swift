//
// This file is part of Canvas.
// Copyright (C) 2016-present  Instructure, Inc.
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

import XCTest
@testable import Core
import TestsFoundation

private let accountResultsUrl = Bundle(for: APITests.self).url(forResource: "APIAccountResults", withExtension: "json")!

class APITests: XCTestCase {

    struct DateHaver: Codable, Equatable {
        let date: Date
    }

    struct InvalidScheme: APIRequestable {
        typealias Response = DateHaver
        let path = "custom://host.tld/api/v1"
    }

    struct InvalidPath: APIRequestable {
        typealias Response = DateHaver
        let path = "<>"
    }

    struct WrongResponse: APIRequestable {
        typealias Response = DateHaver
        var path = accountResultsUrl.absoluteString
    }

    struct GetAccountsSearchRequest: APIRequestable {
        typealias Response = [APIAccountResult]
        let path = accountResultsUrl.absoluteString
    }

    struct UploadBody: APIRequestable {
        typealias Response = DateHaver
        let path = "upload"
        func encode() throws -> Data? {
            return "hello".data(using: .utf8)!
        }
    }

    struct GetNoContent: APIRequestable {
        typealias Response = APINoContent
        let path = accountResultsUrl.absoluteString
    }

    struct ChangeWithoutAnswer: APIGraphQLRequestable {
        struct Variables: Codable, Equatable {
            let id: String
        }
        typealias Response = APINoContent

        static let query = "mutation"
        let variables = Variables(id: "42")
    }

    struct UploadFile: APIRequestable {
        typealias Response = APINoContent
        typealias Body = URL

        let body: URL?
        let path = "/file-upload"
        func encode(_ body: URL) throws -> Data {
            return body.path.data(using: .utf8)!
        }
    }

    struct Exhaustable: APIRequestable {
        typealias Response = [Int]

        let path: String
    }

    var api: API { AppEnvironment.shared.api }
    override func setUp() {
        super.setUp()
        API.resetMocks(useMocks: false)
        LoginSession.clearAll()
        AppEnvironment.shared.userDidLogin(session: .make())
    }

    func testUrlSession() {
        XCTAssertNil(api.urlSession.configuration.urlCache)
    }

    func testBaseURL() {
        let expected = URL(string: "https://foo.com")!
        XCTAssertEqual(API(.make(baseURL: expected)).baseURL, expected)
        XCTAssertEqual(API(.make(baseURL: URL(string: "https://bar.com")!), baseURL: expected).baseURL, expected)
        XCTAssertEqual(API().baseURL, URL(string: "https://school.invalid/"))
    }

    func testMakeRequestInvalidPath() {
        let expectation = XCTestExpectation(description: "request callback runs")
        let task = api.makeRequest(InvalidPath()) { value, response, error in
            XCTAssertNil(value)
            XCTAssertNotNil(response)
            XCTAssertNotNil(error)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 10.0)
        XCTAssertNotNil(task)
    }

    func testMakeRequestUnsupported() {
        let expectation = XCTestExpectation(description: "request callback runs")
        let task = api.makeRequest(InvalidScheme()) { value, response, error in
            XCTAssertNil(value)
            XCTAssertNil(response)
            XCTAssertNotNil(error)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 1.0)
        XCTAssertNotNil(task)
    }

    func testMakeRequestWrongResponse() {
        let expectation = XCTestExpectation(description: "request callback runs")
        let task = api.makeRequest(WrongResponse()) { value, response, error in
            XCTAssertNil(value)
            XCTAssertNotNil(response)
            XCTAssertNotNil(error)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5.0)
        XCTAssertNotNil(task)
    }

    func testSuccess() {
        API.resetMocks()
        api.mock(GetAccountsSearchRequest(), value: [])
        let task = api.makeRequest(GetAccountsSearchRequest()) { value, response, error in
            XCTAssertNotNil(value)
            XCTAssertNil(response)
            XCTAssertNil(error)
        }
        XCTAssertNotNil(task)
    }

    func testNoContentNeeded() {
        let expectation = XCTestExpectation(description: "request callback runs")
        let task = api.makeRequest(GetNoContent()) { value, response, error in
            XCTAssertNil(value)
            XCTAssertNotNil(response)
            XCTAssertNil(error)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5.0)
        XCTAssertNotNil(task)
    }

    func testNoContentWhenServerRefusesShouldGiveError() {
        API.resetMocks()
        var receivedError: Error?

        // WHEN the server refuses
        api.mock(GetNoContent(), data: nil, response: .httpFailure(statusCode: 403))
        api.makeRequest(GetNoContent()) { _, _, error in receivedError = error }
        // THEN
        XCTAssertEqual((receivedError as? NSError)?.code, HttpError.forbidden)

        // WHEN the server has done it
        api.mock(GetNoContent(), data: nil, response: HTTPURLResponse(url: .make(), statusCode: 204, httpVersion: nil, headerFields: nil))
        api.makeRequest(GetNoContent()) { _, _, error in receivedError = error }
        // THEN
        XCTAssertNil(receivedError)
    }

    func testNoContentWhenGraphQLAnswerHasErrorsShouldGiveError() {
        API.resetMocks()
        var receivedError: Error?

        // WHEN the server refuses with the status 200
        api.mock(ChangeWithoutAnswer(), data: Data(#"{"errors":[{"message":"some reason"}]}"#.utf8), response: .httpSuccess)
        api.makeRequest(ChangeWithoutAnswer()) { _, _, error in receivedError = error }
        // THEN
        XCTAssertEqual(receivedError?.localizedDescription, "some reason")

        // WHEN the server has done it
        api.mock(ChangeWithoutAnswer(), data: Data(#"{"data":{}}"#.utf8), response: .httpSuccess)
        api.makeRequest(ChangeWithoutAnswer()) { _, _, error in receivedError = error }
        // THEN
        XCTAssertNil(receivedError)
    }

    func testMakeDownloadRequestErrorNoCallback() {
        let task = api.makeDownloadRequest(URL(string: "custom://host.tld/api/v1")!)
        XCTAssertNotNil(task)
    }

    func testMakeDownloadRequestError() {
        let downloadURL = URL(string: "custom://host.tld/api/v1")!
        let expectation = XCTestExpectation(description: "request callback runs")
        let task = api.makeDownloadRequest(downloadURL) { url, response, error in
            XCTAssertNil(url)
            XCTAssertNil(response)
            XCTAssertNotNil(error)
            expectation.fulfill()
        }
        XCTAssertNotNil(task)
    }

    func testMakeUploadRequest() {
        UUID.mock("testfile")
        let url = URL(fileURLWithPath: "/file.png")
        let request = UploadFile(body: url)
        XCTAssertNoThrow(try api.uploadTask(request))
    }

    func testMakeUploadRequestEncodesToFile() {
        UUID.mock("testfile")
        let url = URL(fileURLWithPath: "/file.png")
        let request = UploadFile(body: url)
        try! api.uploadTask(request)
        let file = URL.Directories.temporary.appendingPathComponent(UUID.string)
        XCTAssert(FileManager.default.fileExists(atPath: file.path))
        let value = try? String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(value, "/file.png")
    }

    func testRefreshToken() {
        API.resetMocks()
        Clock.mockNow(Date())
        let session = LoginSession.make(
            accessToken: "expired-token",
            refreshToken: "refresh-token",
            clientID: "client-id",
            clientSecret: "client-secret"
        )
        AppEnvironment.shared.currentSession = session
        LoginSession.add(session)
        api.loginSession = session
        let url = URL(string: "https://canvas.instructure.com/api/v1/courses")!
        let response = HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)
        api.mock(url: url, response: response)
        let refresh = api.mock(
            PostLoginOAuthRequest(
                client: APIVerifyClient(
                    authorized: true,
                    base_url: api.baseURL,
                    client_id: "client-id",
                    client_secret: "client-secret"
                ),
                refreshToken: "refresh-token"
            ),
            value: .make(accessToken: "new-token", expiresIn: 3600)
        )
        refresh.suspend()
        api.makeRequest(url) { _, _, error in XCTAssertNil(error) }
        api.makeRequest(url) { _, _, error in XCTAssertNil(error) }
        refresh.resume()
        waitUntilTokenRefreshEnds()
        XCTAssertEqual(api.loginSession?.accessToken, "new-token")
        XCTAssertEqual(api.loginSession?.expiresAt, Clock.now.addingTimeInterval(3600))
        XCTAssertEqual(AppEnvironment.shared.currentSession?.accessToken, "new-token")
        XCTAssertTrue(LoginSession.sessions.contains(where: { $0.accessToken == "new-token" }))
        Clock.reset()
    }

    func test_makeRequest_whenTokenWasRenewedOnItsWay_shouldBeSentAgainWithoutAnotherRenewal() {
        API.resetMocks()
        let session = LoginSession.make(
            accessToken: "expired-token",
            refreshToken: "refresh-token",
            clientID: "client-id",
            clientSecret: "client-secret"
        )
        api.loginSession = session
        var renewals = 0
        api.mock(
            PostLoginOAuthRequest(
                client: APIVerifyClient(
                    authorized: true,
                    base_url: api.baseURL,
                    client_id: "client-id",
                    client_secret: "client-secret"
                ),
                refreshToken: "refresh-token"
            )
        ) { _ in
            renewals += 1
            return (.make(accessToken: "newest-token"), nil, nil)
        }
        let url = URL(string: "https://canvas.instructure.com/api/v1/courses")!
        let slowRequest = api.mock(withData: url) { request in
            let isExpired = request.value(forHTTPHeaderField: HttpHeader.authorization)?.contains("expired-token") == true
            return (nil, HTTPURLResponse(url: url, statusCode: isExpired ? 401 : 200, httpVersion: nil, headerFields: nil), nil)
        }
        slowRequest.suspend()
        var statusCode: Int?
        api.makeRequest(url) { _, response, _ in
            statusCode = (response as? HTTPURLResponse)?.statusCode
        }

        // WHEN another request has renewed the token before the answer comes
        api.loginSession = session.refresh(accessToken: "new-token", expiresAt: nil)
        slowRequest.resume()

        // THEN
        XCTAssertEqual(renewals, 0)
        XCTAssertEqual(statusCode, 200)
        XCTAssertEqual(api.loginSession?.accessToken, "new-token")
    }

    func test_makeRequest_whenRefusedAndNobodyIsLoggedIn_shouldTellTheCaller() {
        API.resetMocks()
        api.loginSession = nil
        let url = URL(string: "https://canvas.instructure.com/api/v1/courses")!
        api.mock(url: url, response: HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil))

        var statusCode: Int?
        api.makeRequest(url) { _, response, _ in
            statusCode = (response as? HTTPURLResponse)?.statusCode
        }

        XCTAssertEqual(statusCode, 401)
    }

    func testRefreshTokenNotCurrentSession() {
        API.resetMocks()
        AppEnvironment.shared.currentSession = LoginSession.make(
            accessToken: "expired-token",
            baseURL: URL(string: "https://other.instructure.com")!,
            refreshToken: "refresh-token",
            clientID: "client-id",
            clientSecret: "client-secret"
        )
        let session = LoginSession.make(
            accessToken: "expired-token",
            baseURL: URL(string: "https://canvas.instructure.com")!,
            refreshToken: "refresh-token",
            clientID: "client-id",
            clientSecret: "client-secret"
        )
        LoginSession.add(session)
        api.loginSession = session
        let url = URL(string: "https://canvas.instructure.com/api/v1/courses")!
        let response = HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)
        api.mock(url: url, response: response)
        api.mock(
            PostLoginOAuthRequest(
                client: APIVerifyClient(
                    authorized: true,
                    base_url: api.baseURL,
                    client_id: "client-id",
                    client_secret: "client-secret"
                ),
                refreshToken: "refresh-token"
            ),
            value: .make(accessToken: "new-token")
        )
        api.makeRequest(url) { _, _, error in XCTAssertNil(error) }
        waitUntilTokenRefreshEnds()
        XCTAssertEqual(api.loginSession?.accessToken, "new-token")
        XCTAssertNotEqual(AppEnvironment.shared.currentSession?.accessToken, "new-token")
        XCTAssertTrue(LoginSession.sessions.contains(where: { $0.accessToken == "new-token" }))
    }

    /// The API gets the new login first, and then the keychain and the app get it. On a slow machine a test can see the time between.
    private func waitUntilTokenRefreshEnds(file: StaticString = #file, line: UInt = #line) {
        waitUntil(10, shouldFail: true, file: file, line: line) { !api.refreshTokenInteractor.isTokenRefreshInProgress() }
    }

    func testRefreshTokenError() {
        API.resetMocks()
        let session = LoginSession.make(
            accessToken: "expired-token",
            refreshToken: "refresh-token",
            clientID: "client-id",
            clientSecret: "client-secret"
        )
        api.loginSession = session
        let url = URL(string: "https://canvas.instructure.com/api/v1/courses")!
        let response = HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)
        api.mock(url: url, response: response, error: NSError.internalError())
        api.mock(
            PostLoginOAuthRequest(
                client: APIVerifyClient(
                    authorized: true,
                    base_url: api.baseURL,
                    client_id: "client-id",
                    client_secret: "client-secret"
                ),
                refreshToken: "refresh-token"
            ),
            error: NSError.internalError()
        )
        api.makeRequest(url) { _, _, error in XCTAssertNotNil(error) }
        XCTAssertEqual(api.loginSession?.accessToken, "expired-token")
    }

    func testNoRefreshToken() {
        API.resetMocks()
        AppEnvironment.shared.userDidLogin(session: .make(refreshToken: nil))
        let url = URL(string: "https://canvas.instructure.com/api/v1/courses")!
        let response = HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)
        api.mock(url: url, response: response, error: NSError.internalError())
        api.makeRequest(url) { _, _, error in XCTAssertNotNil(error) }
    }

    func testExhaust() {
        API.resetMocks()
        let request = Exhaustable(path: "/1")
        api.mock(request, value: [1], response: HTTPURLResponse(next: "/2"))
        api.mock(Exhaustable(path: "/2"), value: [2], response: HTTPURLResponse(next: "/3"))
        api.mock(Exhaustable(path: "/3"), value: [3], response: nil)
        var response: [Int]?
        var urlResponse: URLResponse?
        var error: Error?
        api.exhaust(request) {
            response = $0
            urlResponse = $1
            error = $2
        }
        XCTAssertEqual(response, [1, 2, 3])
        XCTAssertNil(urlResponse)
        XCTAssertNil(error)
    }

    func testExhaustError() {
        API.resetMocks()
        let request = Exhaustable(path: "/1")
        api.mock(request, value: [1], response: HTTPURLResponse(next: "/2"))
        api.mock(Exhaustable(path: "/2"), value: [2], response: HTTPURLResponse(next: "/3"))
        api.mock(Exhaustable(path: "/3"), value: nil, error: NSError.internalError())
        var response: [Int]?
        var urlResponse: URLResponse?
        var error: Error?
        api.exhaust(request) {
            response = $0
            urlResponse = $1
            error = $2
        }
        XCTAssertNil(response)
        XCTAssertNil(urlResponse)
        XCTAssertNotNil(error)
    }

    func testRetryOnRateLimitedRequest_403() throws {
        testRetry(forErrorCode: 403, message: "403 Forbidden (Rate Limit Exceeded)\n")
    }

    func testRetryOnRateLimitedRequest_429() throws {
        testRetry(forErrorCode: 429, message: "429 Too Many Requests (Rate Limit Exceeded)")
    }

    private func testRetry(forErrorCode code: Int, message: String) {
        API.resetMocks()

        let request = GetNoContent()

        var invocationCount = 0
        api.mock(withData: request) { _ in
            switch invocationCount {
            case 0:
                invocationCount += 1
                let rateLimitResponse = HTTPURLResponse(url: .make(), statusCode: code, httpVersion: nil, headerFields: nil)!
                let rateLimitData = message.data(using: .utf8)!
                return (data: rateLimitData, response: rateLimitResponse, error: nil)
            case 1:
                invocationCount += 1
                let successResponse = HTTPURLResponse(url: .make(), statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (data: nil, response: successResponse, error: nil)
            default:
                XCTFail("Unexpected number of invocations")
                return (data: nil, response: nil, error: nil)
            }
        }

        let responseExpectation = expectation(description: "API response")
        var receivedResponse: URLResponse?

        // WHEN
        api.makeRequest(request) { _, response, _ in
            // This will be called when the request is re-tried and the mock returns a non rate-limited response.
            receivedResponse = response
            responseExpectation.fulfill()
        }

        // THEN
        wait(for: [responseExpectation], timeout: 5)
        XCTAssertEqual((receivedResponse as? HTTPURLResponse)?.statusCode, 200)
    }
}
