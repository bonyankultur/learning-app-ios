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

/// Stands above the parts of the drawer until the result is saved or the teacher chooses another one. It has a place of its own and covers
/// nothing, so the field for the points is still there.
struct GradeNotSavedLine: View {
    @ObservedObject var viewModel: SpeedGraderSubmissionGradesViewModel
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let message = viewModel.gradeNotSavedMessage {
            VStack(spacing: 0) {
                // The button goes under the text before that would break.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        text(message)
                        Spacer(minLength: 8)
                        retryButton
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        text(message)
                            .padding(.top, 8)
                        retryButton
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .paddingStyle(.horizontal, .standard)

                AUI.Divider()
            }
            .background(Color.backgroundLightest)
            .dynamicTypeSize(...SpeedGraderTabPicker.largestSize)
        }
    }

    private func text(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(Color.textDanger)
                .accessibilityHidden(true)
            Text(message)
                .foregroundStyle(Color.textDarkest)
        }
        .font(.scaledRestrictly(.regular14))
        .accessibilityElement(children: .combine)
        .identifier("SpeedGrader.gradeNotSaved")
    }

    private var retryButton: some View {
        Button(action: viewModel.gradeSavingRetryTapped) {
            Text("Retry", bundle: .teacher)
                .font(.scaledRestrictly(.semibold14))
                .foregroundStyle(Color(Brand.shared.linkColor))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .identifier("SpeedGrader.gradeNotSaved.retryButton")
    }
}
