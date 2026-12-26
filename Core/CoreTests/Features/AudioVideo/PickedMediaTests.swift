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

final class PickedMediaTests: CoreTestCase {

    private static let testData = (
        batchID: "PickedMediaTests",
        text: "some text"
    )
    private lazy var testData = Self.testData

    func test_save_shouldGiveReadableNames() throws {
        XCTAssertEqual(try PickedMedia.save(UIImage.addLine).lastPathComponent, "Picture.jpg")

        let film = try write("trim.42.MOV")
        let copy = try PickedMedia.save(filmAt: film)
        XCTAssertEqual(copy.lastPathComponent, "Film.mov")
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), testData.text)
    }

    func test_save_whenOnlyPNGIsTaken_shouldMakeAPNG() throws {
        let url = try PickedMedia.save(UIImage.addLine, pathExtension: "png")

        XCTAssertEqual(url.lastPathComponent, "Picture.png")
        // The first bytes of each png
        XCTAssertEqual(try Data(contentsOf: url).prefix(4), Data([0x89, 0x50, 0x4E, 0x47]))
    }

    func test_add_whenPhotosAreInTheSameWork_shouldNumberThem() throws {
        let manager = environment.uploadManager

        let files = try (1...3).map { _ in
            try manager.add(url: PickedMedia.save(UIImage.addLine), batchID: testData.batchID)
        }
        XCTAssertEqual(files.map(\.filename), ["Picture.jpg", "Picture 2.jpg", "Picture 3.jpg"])
        XCTAssertEqual(files.map { $0.localFileURL?.lastPathComponent }, ["Picture.jpg", "Picture 2.jpg", "Picture 3.jpg"])

        // WHEN it is another work
        let otherFile = try manager.add(url: PickedMedia.save(UIImage.addLine), batchID: "some other batch")
        // THEN
        XCTAssertEqual(otherFile.filename, "Picture.jpg")
    }

    func test_add_whenFileHasNameOfItsOwn_shouldKeepIt() throws {
        let manager = environment.uploadManager
        _ = try manager.add(url: PickedMedia.save(UIImage.addLine), batchID: testData.batchID)

        let file = try manager.add(url: write("Picture.jpg"), batchID: testData.batchID)

        XCTAssertEqual(file.filename, "Picture.jpg")
    }

    func test_canBeGiven() {
        for name in ["Picture.jpg", "Picture 2.jpg", "Film.mov", "Audio 12.m4a"] {
            XCTAssertEqual(PickedMedia.canBeGiven(name), true, name)
        }
        for name in ["Picture of a house.jpg", "Pictures.jpg", "some name.txt", "2.jpg"] {
            XCTAssertEqual(PickedMedia.canBeGiven(name), false, name)
        }
    }

    // MARK: - Private helpers

    private func write(_ name: String) throws -> URL {
        let url = workingDirectory.appendingPathComponent(name)
        try testData.text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
