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

import Core
import SwiftUI

/// The only way to share what the student handed in. It stands away from the file, so that nobody touches it while grading.
struct StudentFileShareRow: View {
    @ObservedObject var sharer: StudentFileSharer
    @Environment(\.viewController) private var controller
    /// Not used in the body: it draws the text again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let title = sharer.title {
            AUI.ContextItemListCell(
                icon: { Image(systemName: "square.and.arrow.up").frame(width: 24) },
                labels: { Text(title).textStyle(.cellLabel) },
                accessory: {
                    if sharer.isPreparing { ProgressView() }
                },
                isLastItem: true,
                action: { sharer.share(from: controller.value) }
            )
            .disabled(sharer.isPreparing)
            .onDisappear(perform: sharer.cancel)
            .identifier("SpeedGrader.shareFileRow")
        }
    }
}
