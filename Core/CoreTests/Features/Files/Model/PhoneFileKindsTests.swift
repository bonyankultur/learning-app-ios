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
import UniformTypeIdentifiers
import XCTest

final class PhoneFileKindsTests: XCTestCase {

    private static let testData = (
        film: UTType.movie.identifier,
        photo: UTType.image.identifier
    )
    private lazy var testData = Self.testData

    func test_kinds_whenAssignmentTakesAll() {
        let testee = PhoneFileKinds(allowedExtensions: [])

        XCTAssertEqual(testee.photoExtension, "jpg")
        XCTAssertEqual(testee.scan, .photos)
        XCTAssertEqual(testee.cameraTypes, [testData.film, testData.photo])
        XCTAssertEqual(testee.libraryTypes, [testData.film, testData.photo])
        XCTAssertEqual(testee.takesRecording, true)
    }

    func test_photoExtension_shouldBeOneThatTheAssignmentTakes() {
        XCTAssertEqual(PhoneFileKinds(allowedExtensions: ["png", "jpg"]).photoExtension, "jpg")
        XCTAssertEqual(PhoneFileKinds(allowedExtensions: ["JPEG"]).photoExtension, "jpeg")
        XCTAssertEqual(PhoneFileKinds(allowedExtensions: ["pdf", "png"]).photoExtension, "png")
        XCTAssertEqual(PhoneFileKinds(allowedExtensions: ["gif", "pdf"]).photoExtension, nil)
    }

    func test_scan_whenNoPictureIsTaken_shouldBeAPDF() {
        XCTAssertEqual(PhoneFileKinds(allowedExtensions: ["pdf"]).scan, .pdf)
        XCTAssertEqual(PhoneFileKinds(allowedExtensions: ["pdf", "docx"]).scan, .pdf)
        XCTAssertEqual(PhoneFileKinds(allowedExtensions: ["pdf", "jpg"]).scan, .photos)
        XCTAssertEqual(PhoneFileKinds(allowedExtensions: ["docx"]).scan, nil)
    }

    func test_film_whenOnlyMP4IsTaken_shouldComeOnlyFromTheLibrary() {
        var testee = PhoneFileKinds(allowedExtensions: ["mp4"])
        XCTAssertEqual(testee.cameraTypes, [])
        XCTAssertEqual(testee.libraryTypes, [testData.film])

        testee = PhoneFileKinds(allowedExtensions: ["mov"])
        XCTAssertEqual(testee.cameraTypes, [testData.film])
        XCTAssertEqual(testee.libraryTypes, [testData.film])

        testee = PhoneFileKinds(allowedExtensions: ["pdf"])
        XCTAssertEqual(testee.cameraTypes, [])
        XCTAssertEqual(testee.libraryTypes, [])
    }

    func test_takesRecording() {
        XCTAssertEqual(PhoneFileKinds(allowedExtensions: ["m4a", "mp3"]).takesRecording, true)
        XCTAssertEqual(PhoneFileKinds(allowedExtensions: ["mp3"]).takesRecording, false)
    }
}
