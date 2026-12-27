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

    /// The child's view shows the messages, but nobody writes there in the name of the child: it has no page and no button for that.
    /// And where no pupil and no parent has a login, a message would wait there unread.
    public var canWriteMessages: Bool { !isChildView && SchoolLogin.servesPupils }

    /// - parameters:
    ///   - path: With or without a query.
    public func canOpenPage(at path: String) -> Bool {
        var places = path.split(separator: "?").first?.split(separator: "/") ?? []
        // The router leaves these out too.
        if places.starts(with: ["api", "v1"]) { places.removeFirst(2) }
        guard places.first == "conversations" else { return true }
        guard SchoolLogin.servesPupils else { return false }
        guard !canWriteMessages, places.count > 1 else { return true }
        // The settings are only for the signature below a new message.
        return !["compose", "new_message", "settings"].contains(places[1])
    }

    /// The first name of the person, for a short sentence.
    public var firstName: String { userName.split(separator: " ").first.map(String.init) ?? userName }

    /// The title of the question before the app leaves the child's view.
    var leaveChildViewTitle: String {
        let template = firstName.endsWithSoundOfS
            ? String(localized: "Leave %@’ view?", bundle: .core)
            : String(localized: "Leave %@’s view?", bundle: .core)
        return String.localizedStringWithFormat(template, firstName)
    }

    /// The row in the menu that asks the question.
    var leaveChildViewMenuTitle: String {
        let template = firstName.endsWithSoundOfS
            ? String(localized: "Leave %@’ view", bundle: .core)
            : String(localized: "Leave %@’s view", bundle: .core)
        return String.localizedStringWithFormat(template, firstName)
    }

    /// The parent's own login on this phone.
    public func original(in sessions: Set<LoginSession> = LoginSession.sessions) -> LoginSession? {
        guard let originalBaseURL, let originalUserID else { return nil }
        return sessions.first { $0.baseURL == originalBaseURL && $0.userID == originalUserID && $0.masquerader == nil }
    }

    /// Forgets the child's views that this parent has left open on the phone, together with their offline files.
    public func removeSavedChildViews() {
        LoginSession.removeWithOfflineFiles { $0.original(in: [self]) != nil }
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

extension String {
    /// Swedish puts an s after the name, but not after a name that ends with that sound: "Aminas", "Idris".
    var endsWithSoundOfS: Bool {
        ["s", "x", "z"].contains { lowercased().hasSuffix($0) }
    }
}
