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

import Foundation

/// A parent can open the app as their own child, if the server allows it. That is Canvas's "act as user": the parent's own
/// key, with the number of the child on each call.
extension LoginSession {

    public var isChildView: Bool { actAsUserID != nil && !isFakeStudent }

    /// The server lets nobody read or write messages for someone else. So the child's view has no page for them, and no button to one.
    public var hasMessages: Bool { !isChildView }

    /// - parameters:
    ///   - path: With or without a query.
    public func canOpenPage(at path: String) -> Bool {
        var places = path.split(separator: "?").first?.split(separator: "/") ?? []
        // The router leaves these out too.
        if places.starts(with: ["api", "v1"]) { places.removeFirst(2) }
        return hasMessages || (places.first != "conversations" && places.first != "inbox")
    }

    /// For a person who taps a link to a message in the child's view.
    public static var messagesAreInOwnAccount: String { String(localized: "Your messages are in your own account.", bundle: .core) }

    /// The parent's own login on this phone.
    public func original(in sessions: Set<LoginSession> = LoginSession.sessions) -> LoginSession? {
        guard let originalBaseURL, let originalUserID else { return nil }
        return sessions.first { $0.baseURL == originalBaseURL && $0.userID == originalUserID && $0.masquerader == nil }
    }

    /// Forgets the child's views that this parent has left open on the phone.
    public func removeSavedChildViews() {
        LoginSession.sessions.filter { $0.original(in: [self]) != nil }.forEach { LoginSession.remove($0) }
    }

    func childView(of child: APIUser) -> LoginSession {
        LoginSession(
            accessToken: accessToken,
            baseURL: baseURL,
            expiresAt: expiresAt,
            lastUsedAt: Clock.now,
            locale: child.locale ?? child.effective_locale,
            masquerader: baseURL.appendingPathComponent("users").appendingPathComponent(userID),
            refreshToken: refreshToken,
            userAvatarURL: child.avatar_url?.rawValue,
            userID: child.id.value,
            userName: child.short_name,
            userEmail: child.email,
            clientID: clientID,
            clientSecret: clientSecret,
            canvasRegion: canvasRegion
        )
    }
}
