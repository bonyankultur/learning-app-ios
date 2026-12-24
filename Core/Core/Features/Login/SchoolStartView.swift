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

/// The first page: the school's name and one login button. There is no other way in.
struct SchoolStartView: View {

    let school: SchoolLogin?
    let logIn: () -> Void

    private var color: Color { Color(school?.color ?? .textDarkest) }
    /// A dark school colour is made lighter in dark mode, so that the name stays readable.
    private var nameColor: Color { Color((school?.color ?? .textDarkest).ensureContrast(against: .backgroundLightest)) }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Text(verbatim: school?.name ?? "")
                .font(.bold34)
                .foregroundStyle(nameColor)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Spacer()
            Button(action: logIn) {
                Text("Log In", bundle: .core)
                    .font(.semibold18)
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: 480, minHeight: 52)
                    .frame(maxWidth: .infinity)
                    .background(Capsule().fill(color))
            }
            .buttonStyle(.plain)
            .disabled(school == nil)
            .identifier("SchoolStart.logInButton")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.backgroundLightest.ignoresSafeArea())
    }
}
