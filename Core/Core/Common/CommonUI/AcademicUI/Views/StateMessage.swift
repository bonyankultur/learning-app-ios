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

extension AUI {

    /// The one line of text on a screen that is empty or that could not load, for all screens of the app.
    /// A screen that can load again gives `reload`, and then the person gets a button for it.
    public struct StateMessage: View {
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize

        private let text: Text?
        private let reload: (() -> Void)?
        private let reportsError: Bool
        private let file: StaticString

        /// - Parameters:
        ///   - reportsError: The school hears of each error that a person sees. False if the caller tells it with a better name.
        public init(_ text: Text?, reload: (() -> Void)? = nil, reportsError: Bool = true, file: StaticString = #fileID) {
            self.text = text
            self.reload = reload
            self.reportsError = reportsError
            self.file = file
        }

        public var body: some View {
            VStack(spacing: 16) {
                text?
                    .font(.semibold17)
                    .foregroundStyle(.textDarkest)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .identifier("StateMessage.text")
                if let reload {
                    Button(action: reload) {
                        Text("Load Again", bundle: .core)
                            .font(.semibold16)
                            .multilineTextAlignment(.center)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .tint(.brandPrimary)
                    .identifier("StateMessage.reloadButton")
                }
            }
            .paddingStyle(.horizontal, .standard)
            .onAppear {
                // Only a screen that could not load has a button to load again.
                if reload != nil, reportsError { SchoolTelemetry.seen(.screen, file: file) }
            }
        }
    }
}

#if DEBUG

#Preview("Empty") {
    AUI.StateMessage(Text(verbatim: "Nothing to do"))
}

#Preview("Failed") {
    AUI.StateMessage(Text(verbatim: "Could Not Load"), reload: {})
}

#endif
