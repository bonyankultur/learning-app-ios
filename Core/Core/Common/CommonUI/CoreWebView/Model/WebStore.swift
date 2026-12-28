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

import CryptoKit
import WebKit

/// Where the web pages of a person keep their logins, pictures and drafts. The editor of Canvas keeps such a draft by itself, for example of an
/// announcement, and offers it the next time.
///
/// Each person on this device has a store of their own. So nothing of it can meet the next person, nobody has to wait until an old store is
/// empty, and a logout takes away only what belongs to this login. The draft is still there when the system has closed the app, or when the same
/// person logs in again after an interruption.
public enum WebStore {

    /// For each web view of the app, except the login page. It ends with the app if nobody is logged in, or if it is the view of another person.
    public private(set) static var current: WKWebsiteDataStore = .nonPersistent()
    private static var owner: Foundation.UUID?

    /// Call it before the first page of this person.
    static func open(for session: LoginSession) {
        let person = identifier(of: session)
        guard owner != person else { return }
        owner = person
        current = session.actAsUserID == nil ? WKWebsiteDataStore(forIdentifier: person) : .nonPersistent()
    }

    /// Nobody is on the screen any more, but the login can still be saved on the device.
    public static func close() {
        owner = nil
        current = .nonPersistent()
    }

    static func remove(of session: LoginSession) {
        if owner == identifier(of: session) { close() }
        guard session.actAsUserID == nil else { return }
        delete(identifier(of: session))
    }

    /// Call it at the start of the app, before the first page. For logins that have ended in another way, and for a page that has written
    /// something while it closed.
    public static func removeUnused() {
        wakeWebKit()
        emptySharedStoreOnce()
        WKWebsiteDataStore.fetchAllDataStoreIdentifiers { identifiers in
            // Somebody can have logged in by now, so the list is read here.
            unused(identifiers, savedSessions: LoginSession.savedSessions()).forEach(delete)
        }
    }

    /// - parameters:
    ///   - savedSessions: Nil if nobody can read the list. It is not empty then, so nothing is unused.
    static func unused(_ identifiers: [Foundation.UUID], savedSessions: Set<LoginSession>?) -> [Foundation.UUID] {
        guard let savedSessions else { return [] }
        let used = Set(savedSessions.map(identifier))
        return identifiers.filter { !used.contains($0) && $0 != owner }
    }

    /// The system wants a number of this kind as the name of a store. It must be the same after each start.
    ///
    /// The unique name of a login has no port, so two logins could share it, and a logout of one would delete the store of the other.
    static func identifier(of session: LoginSession) -> Foundation.UUID {
        let name = "\(session.uniqueID):\(session.baseURL.port ?? 0)"
        return NSUUID(uuidBytes: Array(SHA256.hash(data: Data(name.utf8)).prefix(16))) as Foundation.UUID
    }

    /// The same person can be back before the answer. What the store has then is theirs.
    static func mustEmpty(_ identifier: Foundation.UUID, isRemoved: Bool) -> Bool { !isRemoved && identifier != owner }

    // MARK: - Private

    /// A question about the stores, or the removal of one, must not be the first thing that the app asks of WebKit. The app ended at each start
    /// after the first one, because only the first one touched a store before that.
    private static func wakeWebKit() {
        _ = WKWebsiteDataStore.default()
    }

    private static func delete(_ identifier: Foundation.UUID) {
        wakeWebKit()
        WKWebsiteDataStore.remove(forIdentifier: identifier) { error in
            guard mustEmpty(identifier, isRemoved: error == nil) else { return }
            // A page that still closes holds the store. Then it becomes empty now, and goes at the next start.
            WKWebsiteDataStore(forIdentifier: identifier).removeAll()
        }
    }

    /// Older versions had one store for all people.
    private static func emptySharedStoreOnce(defaults: UserDefaults = .standard) {
        let key = "has_emptied_shared_web_store"
        guard !defaults.bool(forKey: key) else { return }
        WKWebsiteDataStore.default().removeAll { defaults.set(true, forKey: key) }
    }
}

private extension WKWebsiteDataStore {
    func removeAll(completion: @escaping () -> Void = {}) {
        removeData(ofTypes: Self.allWebsiteDataTypes(), modifiedSince: .distantPast, completionHandler: completion)
    }
}
