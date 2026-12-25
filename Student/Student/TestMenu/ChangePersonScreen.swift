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

struct ChangePersonScreen: View {

    let viewModel: ChangePersonViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if !viewModel.persons.isEmpty {
                    AccountGroup {
                        ForEach(viewModel.persons) { person in
                            row(person)
                            if person != viewModel.persons.last {
                                AccountDivider()
                            }
                        }
                    }
                }
                AccountGroup {
                    TestMenuRow(title: "Logga in med ett annat konto") {
                        viewModel.logInWithAnotherAccount()
                    }
                }
            }
            .padding(16)
        }
        .background(Color.backgroundGrouped)
        .navigationTitle(Text(verbatim: "Byt person"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ person: ChangePersonViewModel.Person) -> some View {
        Button {
            viewModel.open(person)
        } label: {
            AccountRow(session: person.session) {
                if person.isOpen {
                    Image.checkSolid
                        .scaledIcon(size: 20)
                        .foregroundStyle(Color.textDarkest)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(person.isOpen ? .isSelected : [])
        .identifier("TestMenu.person.\(person.session.userID)")
    }
}

#endif
