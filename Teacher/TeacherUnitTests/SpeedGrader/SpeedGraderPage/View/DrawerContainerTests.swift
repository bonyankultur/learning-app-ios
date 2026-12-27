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
@testable import Teacher
import SwiftUI
import TestsFoundation
import XCTest

final class DrawerContainerTests: TeacherTestCase {

    /// With another view, a comment that is not sent yet would be lost when the teacher goes from a recording to a photo.
    func test_content_whenTheDrawerGetsAFixedPlace_shouldStayTheSameView() {
        let model = Model()
        _ = hostSwiftUIController(Page(model: model))
        waitUntil(5, shouldFail: true) { model.appearCount == 1 }

        for height in [300, nil, 200] as [CGFloat?] {
            model.fixedHeight = height
            drainMainQueue()
        }

        XCTAssertEqual(model.appearCount, 1)
        XCTAssertEqual(model.disappearCount, 0)
    }

    private final class Model: ObservableObject {
        @Published var fixedHeight: CGFloat?
        var appearCount = 0
        var disappearCount = 0
    }

    private struct Page: View {
        @ObservedObject var model: Model

        var body: some View {
            DrawerContainer(state: .constant(.mid), minHeight: 100, maxHeight: 500, fixedHeight: model.fixedHeight) {
                Color.clear
                    .onAppear { model.appearCount += 1 }
                    .onDisappear { model.disappearCount += 1 }
            }
        }
    }
}
