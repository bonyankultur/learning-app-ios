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

/// "Change user" in the menu: the person who has logged in, and the own children that a parent may open the app as.
struct ChangeUserView: View {

    @StateObject var viewModel: ChangeUserViewModel
    @Environment(\.appEnvironment) private var env
    @Environment(\.viewController) private var controller
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                group {
                    ForEach(viewModel.persons) { person in
                        row(person)
                        if person != viewModel.persons.last {
                            Divider().padding(.leading, 68)
                        }
                    }
                }
                group { otherAccount }
            }
            .padding(16)
        }
        .background(Color.backgroundGrouped)
        .navigationTitle(Text("Change User", bundle: .core))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    env.router.dismiss(controller)
                } label: {
                    Image.xLine
                }
                .accessibilityLabel(Text("Close", bundle: .core))
                .identifier("ChangeUser.closeButton")
            }
        }
    }

    private func group(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0, content: content)
            .background(Color.backgroundGroupedCell)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func row(_ person: ChangeUserViewModel.Person) -> some View {
        Button {
            viewModel.select(person, from: controller)
        } label: {
            HStack(spacing: 12) {
                Avatar(name: person.session.userName, url: person.session.userAvatarURL, size: 40)
                Text(person.session.userName)
                    .font(.semibold16)
                    .foregroundStyle(Color.textDarkest)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if person.isShown {
                    Image.checkSolid
                        .scaledIcon(size: 20)
                        .foregroundStyle(Color.textDarkest)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(person.isShown ? .isSelected : [])
        .identifier("ChangeUser.person.\(person.session.userID)")
    }

    private var otherAccount: some View {
        Button {
            viewModel.logInWithAnotherAccount(from: controller)
        } label: {
            HStack(spacing: 12) {
                Text("Log in with another account", bundle: .core)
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
        .identifier("ChangeUser.otherAccountButton")
    }
}

#if DEBUG

#Preview {
    let env = PreviewEnvironment()
    env.currentSession = LoginSession(baseURL: URL(string: "https://school.invalid")!, userID: "1", userName: "Parent One")
    return NavigationStack {
        ChangeUserView(viewModel: ChangeUserViewModel(env: env, sessions: []))
    }
}

#endif
