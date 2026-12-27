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

import SwiftUI
import TestsFoundation
import XCTest
@testable import Core

final class FileViewerTests: CoreTestCase {

    private var host: CoreHostingController<FileViewer>!

    override func setUp() {
        super.setUp()
        host = hostSwiftUIController(FileViewer(fileID: "1"))
    }

    override func tearDown() {
        host = nil
        super.tearDown()
    }

    /// The app stood still for ever here.
    func test_change_whenTheOldFileHasTheFocus_shouldEndAndShowTheNewFile() throws {
        let old = try XCTUnwrap(files.first)
        XCTAssertEqual(old.fileID, "1")
        let field = UITextField()
        old.view.addSubview(field)
        XCTAssertEqual(field.becomeFirstResponder(), true)

        // WHEN
        host.rootView.content = FileViewer(fileID: "2")
        waitUntil(5, shouldFail: true) { files.first?.fileID == "2" }

        // THEN
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(old.parent, nil)
        XCTAssertEqual(old.view.superview, nil)
        XCTAssertEqual(field.isFirstResponder, false)
    }

    func test_change_whenThePersonChoosesTwoFilesQuickly_shouldShowTheLastOne() {
        host.rootView.content = FileViewer(fileID: "2")
        host.view.layoutIfNeeded()
        host.rootView.content = FileViewer(fileID: "3")
        waitUntil(5, shouldFail: true) { files.first?.fileID == "3" }
        XCTAssertEqual(files.count, 1)

        // WHEN the same page is only drawn again
        let shown = files.first
        host.rootView.content = FileViewer(fileID: "3")
        drainMainQueue()
        // THEN
        XCTAssertEqual(files.first === shown, true)
    }

    // MARK: - Private helpers

    private var files: [FileDetailsViewController] { files(in: host) }

    private func files(in controller: UIViewController) -> [FileDetailsViewController] {
        controller.children.flatMap { child in
            (child as? FileDetailsViewController).map { [$0] } ?? files(in: child)
        }
    }
}
