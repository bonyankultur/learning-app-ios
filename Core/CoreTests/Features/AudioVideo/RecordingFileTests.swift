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

import XCTest
@testable import Core
import TestsFoundation

final class RecordingFileTests: CoreTestCase {

    // MARK: - Safe name

    func test_safeName() {
        // WHEN the name has characters that a file name can not have
        XCTAssertEqual(RecordingFile.safeName("some: name 19–32"), "some name 19–32")
        XCTAssertEqual(RecordingFile.safeName("../some/name\n2?"), "some name 2")

        // WHEN nothing is left of the name
        XCTAssertEqual(RecordingFile.safeName(" :/ "), "Audio")
    }

    func test_safeName_whenNameIsLong_shouldFitInAFileNameAfterEncoding() {
        let result = RecordingFile.safeName(String(repeating: "س", count: 300))

        XCTAssertEqual(result.count, 33)
    }

    // MARK: - Rename

    func test_rename_shouldMoveTheFileAndKeepItsType() throws {
        let url = try makeRecording()

        let result = RecordingFile.rename(url, to: "some name 1.2")

        XCTAssertEqual(result.lastPathComponent, "some name 1.2.m4a")
        XCTAssertEqual(FileManager.default.fileExists(atPath: result.path), true)
    }

    func test_rename_whenFileCanNotBeMoved_shouldReturnTheOldURL() {
        let url = URL.Directories.temporary.appendingPathComponent("missing file.m4a")

        XCTAssertEqual(RecordingFile.rename(url, to: "some name"), url)
    }

    // MARK: - Recorded comment

    func test_addRecordedComment_shouldAddOneNamedFileToANewBatch() throws {
        let context = FileUploadContext.submissionComment(courseID: "1", assignmentID: "2", userID: "3", attempt: 4)
        let batchID = try environment.uploadManager.addRecordedComment(type: .audio, url: makeRecording(), context: context)

        let files = environment.uploadManager.subscribe(batchID: batchID) {}
        files.refresh()
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(files.first?.filename, "Audio.m4a")
        XCTAssertEqual(files.first?.context, context)
    }

    // MARK: - Private helpers

    private func makeRecording() throws -> URL {
        let url = URL.Directories.temporary.appendingPathComponent("\(UUID.string).m4a")
        try Data("some sound".utf8).write(to: url)
        return url
    }
}
