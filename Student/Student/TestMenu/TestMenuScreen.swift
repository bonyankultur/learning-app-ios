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

struct TestMenuScreen: View {

    let picture: UIImage?

    @Environment(\.appEnvironment) private var env
    @Environment(\.viewController) private var controller

    var body: some View {
        ScrollView {
            AccountGroup {
                TestMenuRow(title: "Byt person") {
                    open(ChangePersonScreen(viewModel: ChangePersonViewModel(env: env)))
                }
                Divider().padding(.leading, 16)
                TestMenuRow(title: "Rapportera fel") {
                    open(FaultReportScreen(picture: picture))
                }
            }
            .padding(16)
        }
        .background(Color.backgroundGrouped)
        .navigationTitle(Text(verbatim: "Testmeny"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    controller.value.dismiss(animated: true)
                } label: {
                    Image.xLine
                }
                .accessibilityLabel(Text("Close", bundle: .core))
            }
        }
        .identifier(TestMenu.sign)
    }

    private func open(_ page: some View) {
        controller.value.navigationController?.pushViewController(CoreHostingController(page, env: env), animated: true)
    }
}

struct TestMenuRow: View {

    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(verbatim: title)
                    .font(.regular16)
                    .foregroundStyle(Color.textDarkest)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                AUI.DisclosureIndicator()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#endif
