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

#if TEST_MENU

@testable import Core
import TestsFoundation
import XCTest

final class FaultReportSenderTests: CoreTestCase {

    private static let testData = (
        picture: Data([1, 2, 3]),
        text: "some text",
        offline: URLError(.notConnectedToInternet),
        refusal: NSError.instructureError("some refusal")
    )
    private lazy var testData = Self.testData

    private var testee: FaultReportSender!
    private var folder: URL!
    /// The names of the files that Canvas was asked for, in their order.
    private var askedNames: [String]!
    private var askedFolders: Set<String?>!
    private var sentTexts: [String]!

    override func setUp() {
        super.setUp()
        folder = workingDirectory.appendingPathComponent("FaultReports", isDirectory: true)
        testee = FaultReportSender(folder: folder, isForTesters: true)
        askedNames = []
        askedFolders = []
        sentTexts = []
        mockCanvas()
    }

    override func tearDown() {
        Clock.reset()
        testee = nil
        folder = nil
        askedNames = nil
        askedFolders = nil
        sentTexts = nil
        super.tearDown()
    }

    // MARK: - Send

    func test_send_shouldPutPictureAndThenTextIntoFolder() throws {
        Clock.mockNow(Date(fromISOString: "2026-12-25T04:21:17Z")!)

        XCTAssertEqual(send(), .sent)

        XCTAssertEqual(askedNames.count, 2)
        let picture = try XCTUnwrap(askedNames.first)
        XCTAssertNotNil(picture.wholeMatch(of: #/report-20261225T042117Z-[a-z0-9]{6}\.jpg/#), picture)
        XCTAssertEqual(askedNames.last, picture.replacingOccurrences(of: ".jpg", with: ".txt"))
        XCTAssertEqual(askedFolders, ["Felrapporter"])
        XCTAssertEqual(sentTexts.last?.contains("some text\n\nTime: "), true)
        XCTAssertEqual(filesOnPhone, [])
    }

    func test_send_whenThereIsNoPicture_shouldSendOnlyText() {
        XCTAssertEqual(send(picture: nil), .sent)

        XCTAssertEqual(askedNames.map { String($0.suffix(4)) }, [".txt"])
    }

    func test_send_whenPictureIsRefused_shouldSayItInText() {
        mockCanvas(errorForPicture: testData.refusal)

        XCTAssertEqual(send(), .sent)

        XCTAssertEqual(sentTexts.last?.contains("\nPicture: not sent"), true)
        XCTAssertEqual(filesOnPhone, [])
    }

    func test_send_whenVersionIsNotForTestersOrNobodyIsLoggedIn_shouldFail() {
        testee = FaultReportSender(folder: folder, isForTesters: false)
        XCTAssertEqual(send(), .failed)

        testee = FaultReportSender(folder: folder, isForTesters: true)
        environment.currentSession = nil
        XCTAssertEqual(send(), .failed)

        XCTAssertEqual(askedNames, [])
        XCTAssertEqual(filesOnPhone, [])
    }

    func test_send_whenParentIsInViewOfChild_shouldUseOwnLoginOfParent() {
        environment.currentSession = currentSession.childView(of: .make(id: "42"))
        environment.api = API(environment.currentSession)

        // The mock is for a request without "as_user_id". A request as the child would get no answer.
        XCTAssertEqual(send(), .sent)
        XCTAssertEqual(askedNames.count, 2)

        // WHEN the parent's login is not on the phone
        LoginSession.clearAll()
        askedNames = []
        // THEN
        XCTAssertEqual(send(), .failed)
        XCTAssertEqual(askedNames, [])
    }

    // MARK: - Wait

    func test_sendWaiting_whenNetworkIsBack_shouldSendWithLoginOfSamePerson() {
        mockCanvas(errorForPicture: testData.offline)
        XCTAssertEqual(send(), .waits)
        XCTAssertEqual(filesOnPhone.count, 2)
        askedNames = []
        mockCanvas()

        // WHEN another person has logged in
        environment.currentSession = .make(userID: "another")
        testee.sendWaiting(env: environment)
        waitForMainAsync()
        // THEN
        XCTAssertEqual(askedNames, [])
        XCTAssertEqual(filesOnPhone.count, 2)

        // WHEN the same person is there again
        environment.currentSession = currentSession
        testee.sendWaiting(env: environment)
        waitUntil(5) { filesOnPhone.isEmpty }
        // THEN
        XCTAssertEqual(askedNames.map { String($0.suffix(4)) }, [".jpg", ".txt"])
        XCTAssertEqual(filesOnPhone, [])
    }

    func test_sendWaiting_whenReportIsOlderThanSevenDays_shouldRemoveIt() {
        mockCanvas(errorForPicture: testData.offline)
        XCTAssertEqual(send(), .waits)

        Clock.mockNow(Date().addDays(6))
        testee.sendWaiting(env: environment)
        waitForMainAsync()
        XCTAssertEqual(filesOnPhone.count, 2)

        // It goes also when another person is there.
        environment.currentSession = .make(userID: "another")
        Clock.mockNow(Date().addDays(8))
        testee.sendWaiting(env: environment)
        XCTAssertEqual(filesOnPhone, [])
    }

    // MARK: - Private helpers

    private var filesOnPhone: [String] {
        let files = FileManager.default.enumerator(atPath: folder.path)?.compactMap { $0 as? String } ?? []
        return files.filter { $0.hasSuffix(".jpg") || $0.hasSuffix(".txt") }
    }

    private func send(picture: Data? = FaultReportSenderTests.testData.picture) -> FaultReport.Outcome? {
        var report = FaultReport(page: nil, env: environment)
        report.text = testData.text
        report.picture = picture
        var result: FaultReport.Outcome?
        let answered = expectation(description: "answered once")
        testee.send(report, env: environment) {
            result = $0
            answered.fulfill()
        }
        wait(for: [answered], timeout: 5)
        return result
    }

    /// Canvas gives a place for each file and then takes it.
    private func mockCanvas(errorForPicture: Error? = nil) {
        let target = FileUploadTarget.make()
        let place = PostFileUploadTargetRequest(context: .myFiles, body: .init(name: "", on_duplicate: .rename, size: 0))
        api.mock(place) { [weak self] request in
            let body = request.httpBody.flatMap { try? APIJSONDecoder().decode(PostFileUploadTargetRequest.Body.self, from: $0) }
            self?.askedNames.append(body?.name ?? "")
            self?.askedFolders.insert(body?.parent_folder_path)
            let error = body?.name.hasSuffix(".jpg") == true ? errorForPicture : nil
            return (error == nil ? target : nil, nil, error)
        }
        api.mock(PostFileUploadRequest(fileURL: testFile, target: target, isBodyFromURL: false)) { [weak self] request in
            self?.sentTexts.append(String(bytes: request.httpBody ?? Data(), encoding: .utf8) ?? "")
            return (.make(), nil, nil)
        }
    }
}

#endif
