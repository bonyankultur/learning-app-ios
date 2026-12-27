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
import XCTest

final class SharedFileTests: CoreTestCase {

    private var saved: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        SharedFile.removeAll()
        saved = URL.Directories.temporary.appendingPathComponent("some_name.pdf")
        try Data("some text".utf8).write(to: saved)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: saved)
        saved = nil
        SharedFile.removeAll()
        try super.tearDownWithError()
    }

    // MARK: - Another person

    func test_removeAll_whenAPersonHasLeft_shouldTakeOnlyTheirFiles() throws {
        let other = LoginSession.make(userID: "some other id")
        let urls = [currentSession, other].compactMap { $0 }.map {
            URL.Directories.temporary.appendingPathComponent("\($0.uniqueID)/7/some_name.pdf")
        }
        for url in urls {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("some text".utf8).write(to: url)
        }
        let copy = try SharedFile(copying: saved, name: "some name")

        SharedFile.removeAll(openedBy: [currentSession])

        XCTAssertEqual(FileManager.default.fileExists(atPath: copy.url.path), false)
        XCTAssertEqual(urls.map { FileManager.default.fileExists(atPath: $0.path) }, [false, true])
        SharedFile.removeAll(openedBy: [other])
    }

    // MARK: - Name

    func test_fileName() {
        XCTAssertEqual(SharedFile.fileName("some name.pdf", of: saved), "some name.pdf")
        XCTAssertEqual(SharedFile.fileName("some name.PDF", of: saved), "some name.pdf")
        // Without the end of the saved file
        XCTAssertEqual(SharedFile.fileName("some name", of: saved), "some name.pdf")
        XCTAssertEqual(SharedFile.fileName("part 1.2", of: saved), "part 1.2.pdf")
        // Signs that cannot be in a name
        XCTAssertEqual(SharedFile.fileName("a/b:c\nd.pdf", of: saved), "a-b-c-d.pdf")
        XCTAssertEqual(SharedFile.fileName("../../some name.pdf", of: saved), "-..-some name.pdf")
        // Nothing is left
        XCTAssertEqual(SharedFile.fileName(" ", of: saved), "some_name.pdf")
        XCTAssertEqual(SharedFile.fileName("..", of: saved), "some_name.pdf")
        XCTAssertEqual(SharedFile.fileName(".pdf", of: saved), "pdf.pdf")
    }

    func test_fileName_whenNameIsLong_shouldFitAndKeepItsEnd() {
        let testee = SharedFile.fileName(String(repeating: "å", count: 200), of: saved)

        XCTAssertLessThanOrEqual(testee.utf8.count, 255)
        XCTAssertEqual(testee.hasSuffix("å.pdf"), true)
    }

    // MARK: - Copy

    func test_copies_whenNamesAreTheSame_shouldNotDisturbEachOther() throws {
        let first = try SharedFile(copying: saved, name: "some name.pdf")
        let second = try SharedFile(copying: saved, name: "some name.pdf")

        first.remove()

        XCTAssertEqual(FileManager.default.fileExists(atPath: first.url.path), false)
        XCTAssertEqual(second.url.lastPathComponent, "some name.pdf")
        XCTAssertEqual(try String(contentsOf: second.url, encoding: .utf8), "some text")
        XCTAssertEqual(FileManager.default.fileExists(atPath: saved.path), true)
    }

    func test_removeAll_shouldRemoveWhatIsLeft() throws {
        let testee = try SharedFile(copying: saved, name: "some name.pdf")

        SharedFile.removeAll()

        XCTAssertEqual(FileManager.default.fileExists(atPath: testee.url.path), false)
        XCTAssertEqual(FileManager.default.fileExists(atPath: saved.path), true)
    }
}
