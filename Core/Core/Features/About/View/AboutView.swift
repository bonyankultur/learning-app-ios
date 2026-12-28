//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

public struct AboutView: View {
    @StateObject private var viewModel = AboutViewModel()
    @Environment(\.displayScale) private var scale: CGFloat
    @Environment(\.viewController) private var controller
    @Environment(\.appEnvironment) private var env
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(viewModel.entries) { entry in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(entry.title)
                            .foregroundColor(.textDarkest)
                            .font(.semibold16, lineHeight: .fit)
                            .padding(.bottom, 2)
                        Text(entry.label)
                            .foregroundColor(.textDark)
                            .font(.regular14, lineHeight: .fit)
                            .accessibilityIdentifier(entry.title)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 14)
                    .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(entry.a11yLabel)
                    Color.borderMedium.frame(height: 1 / scale)
                }
                licencesRow
                Image("instructure", bundle: .core)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 128)
                    .padding(.vertical, 36)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier("AboutView")
        .background(Color.backgroundLightest)
        .navigationTitle(viewModel.title, style: .modal)
    }

    private var licencesRow: some View {
        VStack(spacing: 0) {
            Button {
                env.router.show(CoreHostingController(LicencesScreen()), from: controller)
            } label: {
                HStack {
                    Text("Licences", bundle: .core)
                        .foregroundColor(.textDarkest)
                        .font(.semibold16, lineHeight: .fit)
                    Spacer()
                    AUI.DisclosureIndicator()
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 68)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .identifier("AboutView.licences")
            Color.borderMedium.frame(height: 1 / scale)
        }
    }
}

#if DEBUG

struct AboutView_Previews: PreviewProvider {
    static var previews: some View {
        AboutView()
    }
}

#endif
