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

#if TEST_MENU

import Core
import SwiftUI

/// "Rapportera fel" in the test menu. The facts are collected when the page opens, and nothing leaves the phone before the
/// person presses the button.
struct FaultReportScreen: View {

    let picture: UIImage?

    @State private var report: FaultReport?
    @State private var text = ""
    @State private var outcome: FaultReport.Outcome?
    @State private var isSending = false

    @Environment(\.appEnvironment) private var env
    @Environment(\.viewController) private var controller
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                switch outcome {
                case .sent:
                    message("Rapporten är skickad")
                case .waits:
                    message("Skickas när du är online")
                case .failed:
                    message("Rapporten kunde inte skickas")
                    form
                case nil:
                    form
                }
            }
            .padding(16)
        }
        .background(Color.backgroundGrouped)
        .navigationTitle(Text(verbatim: "Rapportera fel"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: collectFacts)
    }

    @ViewBuilder
    private var form: some View {
        if let picture {
            Image(uiImage: picture)
                .resizable()
                .scaledToFit()
                .frame(height: 200)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel(Text(verbatim: "Bild av sidan"))
        }
        AccountGroup {
            AUI.TextEditorCell(label: Text(verbatim: "Vad gick fel?"), text: $text)
                .identifier("FaultReport.textField")
        }
        Button(action: send) {
            Text(verbatim: isSending ? "Skickar…" : "Skicka")
                .font(.semibold16)
                .foregroundStyle(Color(Brand.shared.buttonPrimaryText))
                .padding(8)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Color(Brand.shared.buttonPrimaryBackground), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isSending)
        .identifier("FaultReport.sendButton")
    }

    private func message(_ text: String) -> some View {
        AccountGroup {
            Text(verbatim: text)
                .font(.regular16)
                .foregroundStyle(Color.textDarkest)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
    }

    private func collectFacts() {
        guard report == nil else { return }
        let page = controller.value
        report = FaultReport(page: page.navigationController?.presentingViewController ?? page.presentingViewController, env: env)
    }

    private func send() {
        guard var report else { return }
        report.text = text
        report.picture = picture.flatMap(smallPicture)
        isSending = true
        report.send(env: env) {
            isSending = false
            outcome = $0
        }
    }

    /// At most about 1 MB, for a slow network.
    private func smallPicture(_ picture: UIImage) -> Data? {
        let sizes = [0.7, 0.5, 0.3, 0.1].lazy.compactMap { picture.jpegData(compressionQuality: $0) }
        return sizes.first { $0.count <= 1_000_000 } ?? picture.jpegData(compressionQuality: 0.05)
    }
}

#endif
