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

/// The first page: the school's logo and one login button. There is no other way in.
/// The people who have logged in here before stand between them. This is Canvas's own list "Previous Logins".
struct SchoolStartView: View {

    let school: SchoolLogin?
    @StateObject var viewModel: SchoolStartViewModel
    let logIn: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var color: Color { Color(school?.color ?? .textDarkest) }
    /// A dark school colour is made lighter in dark mode, so that the name stays readable.
    private var nameColor: Color { Color((school?.color ?? .textDarkest).ensureContrast(against: .backgroundLightest)) }

    /// White on a light colour is not readable. A school without a colour has such a button in dark mode.
    private var buttonTextColor: Color {
        let background = school?.color ?? .textDarkest
        return Color(UIColor.getColor(
            dark: Self.textColor(on: background.variantForDarkMode),
            light: Self.textColor(on: background.variantForLightMode)
        ))
    }

    private static func textColor(on background: UIColor) -> UIColor {
        background.contrast(against: .white) >= 3 ? .white : .black
    }

    var body: some View {
        VStack(spacing: 0) {
            if viewModel.accounts.isEmpty {
                Spacer()
                logo
                Spacer()
                Spacer()
            } else {
                logo
                    .padding(.top, 48)
                    .padding(.bottom, 32)
                ScrollView {
                    savedAccounts
                        .frame(maxWidth: 480)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 24)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            Button(action: logIn) {
                buttonText
                    .font(.semibold18)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(buttonTextColor)
                    .padding(.vertical, 8)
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
        .background(pageColor.ignoresSafeArea())
        .animation(.default, value: viewModel.accounts)
    }

    private var pageColor: Color {
        viewModel.accounts.isEmpty ? .backgroundLightest : .backgroundGrouped
    }

    private var buttonText: Text {
        viewModel.accounts.isEmpty
            ? Text("Log In", bundle: .core)
            : Text("Log in with another account", bundle: .core)
    }

    private var savedAccounts: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Previous Logins", bundle: .core)
                .font(.semibold16)
                .foregroundStyle(Color.textDarkest)
                .accessibilityAddTraits(.isHeader)
            AccountGroup {
                ForEach(viewModel.accounts, id: \.self) { account in
                    row(account)
                    if account != viewModel.accounts.last {
                        AccountDivider()
                    }
                }
            }
        }
    }

    private func row(_ account: LoginSession) -> some View {
        HStack(spacing: 0) {
            Button {
                viewModel.open(account)
            } label: {
                AccountRow(session: account) {}
            }
            .buttonStyle(.plain)
            .identifier("SchoolStart.account.\(account.userID)")
            Button {
                viewModel.remove(account)
            } label: {
                Image.xLine
                    .scaledIcon(size: 20)
                    .foregroundStyle(Color.textDark)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Remove \(account.userName)", bundle: .core))
            .identifier("SchoolStart.removeButton.\(account.userID)")
            .padding(.trailing, 4)
        }
    }

    private var logo: some View {
        logoOrName
            .accessibilityAddTraits(.isHeader)
    }

    /// A school without a logo file shows its name.
    @ViewBuilder
    private var logoOrName: some View {
        if let picture = SchoolLogin.picture(.logo, isDark: colorScheme == .dark) {
            Image(uiImage: picture)
                .resizable()
                .scaledToFit()
                .frame(width: 200)
                .accessibilityLabel(Text(verbatim: school?.name ?? ""))
        } else {
            Text(verbatim: school?.name ?? "")
                .font(.bold34)
                .foregroundStyle(nameColor)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
        }
    }
}
