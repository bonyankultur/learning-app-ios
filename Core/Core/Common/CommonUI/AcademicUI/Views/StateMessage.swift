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
        private let advice: Text?
        private let reload: (() -> Void)?
        private let reportsError: Bool
        private let file: StaticString

        /// - Parameters:
        ///   - reportsError: The school hears of each error that a person sees. False if the caller tells it with a better name.
        public init(_ text: Text?, reload: (() -> Void)? = nil, reportsError: Bool = true, file: StaticString = #fileID) {
            // Only a screen that could not load has a button to load again.
            self.init(text, advice: nil, reload: reload, reportsError: reportsError && reload != nil, file: file)
        }

        private init(_ text: Text?, advice: Text?, reload: (() -> Void)?, reportsError: Bool, file: StaticString) {
            self.text = text
            self.advice = advice
            self.reload = reload
            self.reportsError = reportsError
            self.file = file
        }

        /// For a whole page that could not load and has nothing saved. It has room to say what the person can do. If a new try cannot
        /// help, there is no button.
        /// - Parameters:
        ///   - failure: The default is for a page that does not know the reason.
        ///   - reload: Nil if the page has no way to load again.
        public static func failedPage(
            _ failure: LoadFailure = .serverFault,
            reportsError: Bool = true,
            file: StaticString = #fileID,
            reload: (() -> Void)?
        ) -> StateMessage {
            let advice: Text? = switch failure {
            case .noNetwork: Text("Check the network and try again.", bundle: .core)
            case .serverFault: Text("Try again in a while.", bundle: .core)
            case .noAccess: nil
            }
            return StateMessage(
                Text("Could Not Load", bundle: .core),
                advice: advice,
                reload: failure == .noAccess ? nil : reload,
                reportsError: reportsError,
                file: file
            )
        }

        public var body: some View {
            VStack(spacing: 16) {
                VStack(spacing: 4) {
                    text?
                        .font(.semibold17)
                        .foregroundStyle(.textDarkest)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                        .identifier("StateMessage.text")
                    advice?
                        .font(.regular16)
                        .foregroundStyle(.textDark)
                        .multilineTextAlignment(.center)
                        .identifier("StateMessage.advice")
                }
                if let reload {
                    Button(action: reload) {
                        (advice == nil ? Text("Load Again", bundle: .core) : Text("Retry", bundle: .core))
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
                if reportsError { SchoolTelemetry.seen(.screen, file: file) }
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

#Preview("Failed page") {
    AUI.StateMessage.failedPage(.noNetwork) {}
}

#endif
