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
///
/// If the server has ended the login of this person, a quiet line says it. The app asks only the person on the screen to log in again,
/// so for all others this line is the only sign.
public struct AccountRow<Trailing: View>: View {

    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let session: LoginSession
    let trailing: () -> Trailing

    public init(session: LoginSession, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.session = session
        self.trailing = trailing
    }

    public var body: some View {
        HStack(spacing: 12) {
            Avatar(name: session.userName, url: session.userAvatarURL, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.userName)
                    .font(.semibold16)
                    .foregroundStyle(Color.textDarkest)
                if let loginLine {
                    Text(loginLine)
                        .font(.regular13)
                        .foregroundStyle(Color.textDark)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(spokenText))
            trailing()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    var loginLine: String? {
        session.needsLogin == true ? String(localized: "Log In Again", bundle: .core) : nil
    }

    var spokenText: String {
        [session.userName, loginLine].compactMap { $0 }.joined(separator: ", ")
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
