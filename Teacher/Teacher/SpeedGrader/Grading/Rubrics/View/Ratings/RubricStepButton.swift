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

/// One of the two steps beside the name of a criterion. A tap on the chosen one takes the choice away.
struct RubricStepButton: View {
    @ObservedObject var viewModel: RubricRatingViewModel
    let criterion: String
    /// Not used in the body: it draws the text again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let shape = RoundedRectangle(cornerRadius: 12)

    var body: some View {
        Button {
            viewModel.isSelected.toggle()
        } label: {
            Text(viewModel.value)
                .font(viewModel.isSelected ? .bold16 : .regular16)
                .foregroundStyle(viewModel.isSelected ? Color.textLightest : Color.textDarkest)
                .padding(.horizontal, 4)
                .frame(minWidth: 44, minHeight: 44)
                .background { if viewModel.isSelected { shape.fill(.tint) } }
                .overlay { if !viewModel.isSelected { shape.strokeBorder(Color.borderMedium) } }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: [criterion, viewModel.accessibilityLabel].joined(separator: ", ")))
        .accessibilityValue(viewModel.value)
        .accessibilityAddTraits(viewModel.isSelected ? .isSelected : [])
    }
}
