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

/// One person in a list of accounts: the picture and the name. "Change user" and the start page show the same row.
public struct AccountRow<Trailing: View>: View {

    let session: LoginSession
    let trailing: () -> Trailing

    public init(session: LoginSession, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.session = session
        self.trailing = trailing
    }

    public var body: some View {
        HStack(spacing: 12) {
            Avatar(name: session.userName, url: session.userAvatarURL, size: 40)
            Text(session.userName)
                .font(.semibold16)
                .foregroundStyle(Color.textDarkest)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// The rounded box around such rows.
public struct AccountGroup<Content: View>: View {

    let content: () -> Content

    public init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    public var body: some View {
        VStack(spacing: 0, content: content)
            .background(Color.backgroundGroupedCell)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// The line between two rows. It starts where the names start.
public struct AccountDivider: View {

    public init() {}

    public var body: some View {
        Divider().padding(.leading, 68)
    }
}
