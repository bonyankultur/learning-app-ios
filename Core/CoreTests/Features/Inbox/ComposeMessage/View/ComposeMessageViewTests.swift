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

final class ComposeMessageViewTests: CoreTestCase {

    private static let testData = (
        pupil: Recipient(id: "2", name: "name 2", avatarURL: nil),
        guardian: Recipient(id: "4", name: "guardian 4", avatarURL: nil)
    )
    private lazy var testData = Self.testData

    private var page: CoreHostingController<ComposeMessageView>!

    override func setUp() {
        super.setUp()
        UnsentRecording.forgetAll()
        page = ComposeMessageAssembly.makeComposeMessageViewController(
            options: .init(fieldsContents: .init(
                selectedContext: .init(name: "some name", context: .course("42")),
                selectedRecipients: [testData.pupil]
            )),
            env: environment
        ) as? CoreHostingController<ComposeMessageView>
    }

    override func tearDown() {
        page.dismiss(animated: false)
        page = nil
        super.tearDown()
    }

    // MARK: - What is lost when a sheet closes

    func test_photoLibrary_shouldLoseNothing() {
        model.isImagePickerVisible = true

        assertSheetLosesNothing()
    }

    func test_audioRecorder_whenNothingIsRecorded_shouldLoseNothing() {
        model.isAudioRecordVisible = true

        assertSheetLosesNothing()
    }

    func test_listOfReceivers_shouldLoseNothing() {
        model.openedList = .init(recipient: nil)

        assertSheetLosesNothing()
    }

    func test_namesOfAFamily_shouldLoseNothing() {
        model.families.openedFamily = PupilFamily(pupil: testData.pupil, guardians: [testData.guardian], hasLogin: true)

        assertSheetLosesNothing()
    }

    /// A simulator cannot open the camera, so this looks at the type of the view.
    func test_camera_shouldNotSayThatNothingIsLost() {
        let mark = "LosesNothingMark"
        let pickers = ComposeMessagePickers(model: model)
        XCTAssertEqual(String(reflecting: type(of: pickers.photoLibrary)).contains(mark), true)
        XCTAssertEqual(String(reflecting: type(of: pickers.camera)).contains(mark), false)
    }

    // MARK: - Private helpers

    private var model: ComposeMessageViewModel { page.rootView.content.model }

    private func assertSheetLosesNothing(file: StaticString = #filePath, line: UInt = #line) {
        window.rootViewController = page
        waitUntil(5, shouldFail: true, file: file, line: line) { page.presentedViewController?.viewIfLoaded?.window != nil }
        waitUntil(5) { UnsentPages.loss(env: environment) == .nothing }
        XCTAssertNotNil(page.presentedViewController, file: file, line: line)
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing, file: file, line: line)
    }
}
