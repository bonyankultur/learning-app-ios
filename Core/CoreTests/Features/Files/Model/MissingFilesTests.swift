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

final class MissingFilesTests: CoreTestCase {

    func test_uploadError_shouldBringTheSameBack() {
        for testee in [MissingFiles(arrived: 7, sent: 42, name: nil), MissingFiles(arrived: 7, sent: 42, name: "some | name.txt")] {
            XCTAssertEqual(MissingFiles(uploadError: testee.uploadError), testee)
        }
        XCTAssertEqual(MissingFiles(uploadError: nil), nil)
        XCTAssertEqual(MissingFiles(uploadError: "some error"), nil)
        XCTAssertEqual(MissingFiles(uploadError: KeptReason.closedAssignment.text), nil)
    }

    func test_init_shouldCountTheFilesOfTheAnswer() {
        let files = ["5", "6", "7"].map(makeFile)
        let make = { (ids: [String]?) in
            MissingFiles(answer: .make(attachments: ids?.map { APIFile.make(id: ID($0)) }), files: files)
        }

        XCTAssertEqual(make(["5", "6", "7"]), nil)
        XCTAssertEqual(make(["5"]), MissingFiles(arrived: 1, sent: 3, name: nil))

        // WHEN only one is missing
        XCTAssertEqual(make(["5", "7"]), MissingFiles(arrived: 2, sent: 3, name: "name 6.txt"))

        // WHEN the server has made copies with other numbers
        XCTAssertEqual(make(["5", "8", "9"]), nil)
        XCTAssertEqual(make(["5", "8"]), MissingFiles(arrived: 2, sent: 3, name: nil))

        // WHEN the answer does not name the files
        XCTAssertEqual(make(nil), nil)
        XCTAssertEqual(make([]), nil)
    }

    func test_text_shouldNameOnlyTheMissingFile() {
        let missingFiles = MissingFiles(arrived: 1, sent: 2, name: "name 6.txt")
        let files = ["5", "6"].map(makeFile)
        files.forEach { $0.uploadError = missingFiles.uploadError }

        XCTAssertEqual(missingFiles.text, "name 6.txt did not arrive.")
        XCTAssertEqual(files.map { $0.failureText(in: files) }, ["1 of 2 files arrived. All are still here.", "name 6.txt did not arrive."])
    }

    // MARK: - Next attempt

    func test_nextAttempt() {
        let assignment = Assignment.make(from: .make(allowed_attempts: -1, submission: .make(attempt: 2)), in: databaseClient)
        XCTAssertEqual(NextAttempt(for: assignment), .free)

        assignment.allowedAttempts = 3
        XCTAssertEqual(NextAttempt(for: assignment), .counts)

        assignment.allowedAttempts = 2
        XCTAssertEqual(NextAttempt(for: assignment), .notPossible)

        assignment.allowedAttempts = -1
        assignment.lockAt = Clock.now - 60
        XCTAssertEqual(NextAttempt(for: assignment), .notPossible)
    }

    // MARK: - Private helpers

    private func makeFile(id: String) -> File {
        let file: File = databaseClient.insert()
        file.filename = "name \(id).txt"
        file.id = id
        return file
    }
}
