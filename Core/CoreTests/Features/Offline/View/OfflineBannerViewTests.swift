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

final class OfflineBannerViewTests: CoreTestCase {

    /// The xib has no words, so these come from the texts that are translated.
    func test_labels_shouldHaveTheirWords() {
        let testee = OfflineBannerView.create(viewModel: OfflineBannerViewModel(interactor: OfflineModeInteractorMock()))

        XCTAssertEqual(testee.offlineLabel.text, "Offline")
        XCTAssertEqual(testee.onlineLabel.text, "Back Online")
    }
}
