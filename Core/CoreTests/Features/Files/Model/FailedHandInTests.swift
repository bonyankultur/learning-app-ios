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

final class FailedHandInTests: CoreTestCase {

    private static let testData = (
        uploadFault: "The file could not be uploaded. It is still here.",
        handInFault: "The submission did not arrive. The files are still here."
    )
    private lazy var testData = Self.testData

    // MARK: - One file has failed

    func test_oneFileHasFailed_shouldOnlyBeAFaultOfThatFile() {
        let failed = makeFile("name 1.jpg", id: nil, error: "some error")
        let arrived = makeFile("name 2.jpg", id: "2", error: nil)
        let testee = FailedHandIn(files: [failed, arrived], allowedExtensions: [])

        XCTAssertNotNil(testee)
        XCTAssertEqual(testee?.headline, nil)
        XCTAssertEqual(testee?.row(of: failed), .failed(testData.uploadFault))
        XCTAssertEqual(testee?.row(of: arrived), .ready)
    }

    func test_oneFileHasFailed_whenAnOlderVersionHasMarkedTheOtherToo_shouldBeTheSame() {
        let failed = makeFile("name 1.jpg", id: nil, error: "some error")
        let arrived = makeFile("name 2.jpg", id: nil, error: "The submission did not arrive. The file is still here.")
        let testee = FailedHandIn(files: [failed, arrived], allowedExtensions: [])

        XCTAssertNotNil(testee)
        XCTAssertEqual(testee?.headline, nil)
        XCTAssertEqual(testee?.row(of: failed), .failed(testData.uploadFault))
        XCTAssertEqual(testee?.row(of: arrived), .ready)
    }

    func test_oneFileCannotBeUsed_shouldSayWhyInItsRow() {
        let tooLarge = makeFile("name 1.jpg", id: nil, error: KeptReason.tooLarge.text)
        let wrongKind = makeFile("name 2.jpg", id: nil, error: KeptReason.wrongKindOfFile.text)
        let testee = FailedHandIn(files: [tooLarge, wrongKind], allowedExtensions: ["pdf"])

        XCTAssertNotNil(testee)
        XCTAssertEqual(testee?.headline, nil)
        XCTAssertEqual(testee?.row(of: tooLarge), .failed("The file is too large."))
        XCTAssertEqual(testee?.row(of: wrongKind), .failed("The assignment takes pdf."))
    }

    // MARK: - The hand-in has failed

    func test_handInHasFailed_shouldStandOneTimeAboveTheFiles() {
        // The server refuses the hand-in, and only one file has the mark
        let marked = makeFile("name 1.jpg", id: "1", error: "some text of the server")
        let other = makeFile("name 2.jpg", id: "2", error: nil)
        var testee = FailedHandIn(files: [marked, other], allowedExtensions: [])
        XCTAssertEqual(testee?.headline, testData.handInFault)
        XCTAssertEqual(testee?.row(of: marked), .ready)
        XCTAssertEqual(testee?.row(of: other), .ready)

        // WHEN there is one file
        testee = FailedHandIn(files: [marked], allowedExtensions: [])
        // THEN
        XCTAssertEqual(testee?.headline, "The submission did not arrive. The file is still here.")
    }

    func test_reasonOfTheWork_shouldStandAboveTheFiles() {
        let marked = makeFile("name 1.jpg", id: "1", error: KeptReason.closedAssignment.text)
        let other = makeFile("name 2.jpg", id: "2", error: nil)
        var testee = FailedHandIn(files: [marked, other], allowedExtensions: [])
        XCTAssertEqual(testee?.headline, "This assignment takes no more submissions.")
        XCTAssertEqual(testee?.row(of: marked), .chosen)
        XCTAssertEqual(testee?.row(of: other), .chosen)

        // WHEN the person has stopped it, and one file was not there yet
        marked.uploadError = KeptReason.stoppedByPerson.text
        other.uploadError = KeptReason.stoppedByPerson.text
        other.id = nil
        testee = FailedHandIn(files: [marked, other], allowedExtensions: [])
        // THEN
        XCTAssertEqual(testee?.headline, "You canceled the submission.")
        XCTAssertEqual(testee?.row(of: marked), .ready)
        XCTAssertEqual(testee?.row(of: other), .chosen)
    }

    // MARK: - No failed hand-in

    func test_init_whenItIsNoFailedHandIn_shouldBeNil() {
        let file = makeFile("name 1.jpg", id: "1", error: nil)
        XCTAssertNil(FailedHandIn(files: [file], allowedExtensions: []))

        file.uploadError = MissingFiles(arrived: 1, sent: 2, name: nil).uploadError
        XCTAssertNil(FailedHandIn(files: [file], allowedExtensions: []))

        file.uploadError = "some error"
        file.context = .submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: nil)
        XCTAssertNil(FailedHandIn(files: [file], allowedExtensions: []))
    }

    // MARK: - Private helpers

    private func makeFile(_ name: String, id: String?, error: String?) -> File {
        let file: File = databaseClient.insert()
        file.filename = name
        file.localFileURL = URL(fileURLWithPath: "/\(name)")
        file.id = id
        file.uploadError = error
        file.context = .submission(courseID: "1", assignmentID: "2", comment: nil)
        return file
    }
}
