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

/// A request can take a minute before it fails. Without a word, the person thinks that the app hangs.
enum SlowLoading {
    static let delay: TimeInterval = 10
    static var text: String { String(localized: "This is taking longer than usual.", bundle: .core) }
}

extension View {
    /// For the ring of a whole page: after some seconds, a quiet line under it says that it takes longer than usual.
    public func tellsWhenSlow() -> some View {
        modifier(SlowLoadingModifier())
    }
}

private struct SlowLoadingModifier: ViewModifier {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var isSlow = false

    func body(content: Content) -> some View {
        VStack(spacing: 12) {
            content
            if isSlow {
                Text(SlowLoading.text)
                    .font(.regular14)
                    .foregroundStyle(.textDark)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .identifier("SlowLoading.text")
            }
        }
        .task {
            // It is cancelled when the ring goes away.
            guard (try? await Task.sleep(for: .seconds(SlowLoading.delay))) != nil else { return }
            withAnimation { isSlow = true }
        }
    }
}
