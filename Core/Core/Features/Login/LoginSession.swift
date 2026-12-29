//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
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

public struct LoginSession: Codable, Hashable {
    public let accessToken: String?
    public let baseURL: URL
    public let expiresAt: Date?
    public let lastUsedAt: Date
    public let locale: String?
    public let masquerader: URL?
    public let refreshToken: String?
    public let userAvatarURL: URL?
    public let userID: String
    public let userName: String
    public let userEmail: String?
    public let clientID: String?
    public let clientSecret: String?
    public let canvasRegion: String?
    /// True if the server has ended this login, so that its person must log in again. Nil in all other logins, also in those that an
    /// older version of the app has saved. A new login does not have it, so it goes away by itself.
    public private(set) var needsLogin: Bool?

    /** Returns the acted user's ID. If the session isn't masquaraded this property returns nil. */
    public var actAsUserID: String? {
        return masquerader == nil ? nil : userID
    }

    public var originalUserID: String? {
        return masquerader?.lastPathComponent
    }

    public var originalBaseURL: URL? {
        guard let masquerader, let host = masquerader.host else { return nil }
        // Without the port, the app does not find the person's own login again, and it logs them out.
        let port = masquerader.port.map { ":\($0)" } ?? ""
        return URL(string: "https://\(host)\(port)")
    }

    public var isFakeStudent: Bool {
        masquerader?.path.split(separator: "/").first == "fake-students"
    }

    public var uniqueID: String {
        return [
            baseURL.host,
            originalBaseURL?.host,
            userID,
            originalUserID
        ]
        .joined(separator: "-")
    }

    public init(
        accessToken: String? = nil,
        baseURL: URL,
        expiresAt: Date? = nil,
        lastUsedAt: Date = Date(),
        locale: String? = nil,
        masquerader: URL? = nil,
        refreshToken: String? = nil,
        userAvatarURL: URL? = nil,
        userID: String,
        userName: String,
        userEmail: String? = nil,
        clientID: String? = nil,
        clientSecret: String? = nil,
        canvasRegion: String? = nil,
        isFakeStudent: Bool = false,
        needsLogin: Bool? = nil
    ) {
        self.accessToken = accessToken
        // remove trailing slash
        var components = URLComponents.parse(baseURL)
        components.path = ""
        self.baseURL = components.url ?? baseURL
        self.expiresAt = expiresAt
        self.lastUsedAt = lastUsedAt
        self.locale = locale
        self.masquerader = masquerader
        self.refreshToken = refreshToken
        self.userAvatarURL = userAvatarURL
        self.userID = userID
        self.userName = userName
        self.userEmail = userEmail
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.canvasRegion = canvasRegion
        self.needsLogin = needsLogin
    }

    // Only keep 1 entry per account user
    public func hash(into hasher: inout Hasher) {
        hasher.combine(baseURL)
        hasher.combine(masquerader)
        hasher.combine(userID)
    }

    public static func == (lhs: LoginSession, rhs: LoginSession) -> Bool {
        return (
            lhs.baseURL == rhs.baseURL &&
            lhs.masquerader == rhs.masquerader &&
            lhs.userID == rhs.userID
        )
    }

    public func bumpLastUsedAt() -> LoginSession {
        return LoginSession(
            accessToken: accessToken,
            baseURL: baseURL,
            expiresAt: expiresAt,
            lastUsedAt: Clock.now,
            locale: locale,
            masquerader: masquerader,
            refreshToken: refreshToken,
            userAvatarURL: userAvatarURL,
            userID: userID,
            userName: userName,
            userEmail: userEmail,
            clientID: clientID,
            clientSecret: clientSecret,
            canvasRegion: canvasRegion,
            needsLogin: needsLogin
        )
    }

    /// - parameters:
    ///   - refreshToken: If `nil` is passed here then the old refresh token will be kept.
    public func refresh(
        accessToken: String,
        expiresAt: Date?,
        refreshToken: String? = nil
    ) -> LoginSession {
        return LoginSession(
            accessToken: accessToken,
            baseURL: baseURL,
            expiresAt: expiresAt,
            lastUsedAt: lastUsedAt,
            locale: locale,
            masquerader: masquerader,
            refreshToken: refreshToken ?? self.refreshToken,
            userAvatarURL: userAvatarURL,
            userID: userID,
            userName: userName,
            userEmail: userEmail,
            clientID: clientID,
            clientSecret: clientSecret,
            canvasRegion: canvasRegion
        )
    }

    /// The same account after its person has logged in again. It is not used more than before: the account that was used last opens at
    /// the start of the app and gives the widgets their data, and that can be another person's.
    func loggedInAgain(with newLogin: LoginSession) -> LoginSession {
        LoginSession(
            accessToken: newLogin.accessToken,
            baseURL: baseURL,
            expiresAt: newLogin.expiresAt,
            lastUsedAt: lastUsedAt,
            locale: locale,
            masquerader: masquerader,
            refreshToken: newLogin.refreshToken,
            userAvatarURL: userAvatarURL,
            userID: userID,
            userName: userName,
            userEmail: userEmail,
            clientID: newLogin.clientID,
            clientSecret: newLogin.clientSecret,
            canvasRegion: canvasRegion
        )
    }

    /// Marks the saved account of a login that the server has ended, so that the list of accounts can say it, also after the app was closed.
    ///
    /// The person can have logged out or in again since. Each login has a refresh token of its own, so only the login that has ended gets
    /// the mark. A child's view uses the login of the parent, and only the parent is in the list.
    static func markAsEnded(_ login: LoginSession) {
        let account = login.isChildView ? login.original() : sessions.first { $0 == login }
        guard var account, account.refreshToken == login.refreshToken else { return }
        account.needsLogin = true
        add(account)
    }

    // MARK: - Persistence into keychain

    public enum Key: String, CaseIterable {
        case users = "CanvasUsers"
        case fakeStudents = "FakeStudents"
    }

    public static var sessions: Set<LoginSession> {
        get { return getSessions() }
        set { setSessions(newValue) }
    }

    /// The same as `sessions`, for work that must not take a list that nobody can read for an empty one.
    /// - returns: Nil if the list cannot be read, for example before the first unlock of the phone, or if there has never been one.
    static func savedSessions(in keychain: Keychain = .app) -> Set<LoginSession>? {
        guard let users: Set<LoginSession> = keychain.getJSON(for: Key.users.rawValue) else { return nil }
        guard keychain.getData(for: Key.fakeStudents.rawValue) != nil else { return users }
        guard let fakeStudents: Set<LoginSession> = keychain.getJSON(for: Key.fakeStudents.rawValue) else { return nil }
        return users.union(fakeStudents)
    }

    public static var mostRecent: LoginSession? {
        return mostRecent(in: .app, forKey: .users)
    }

    public static func mostRecent(in keychain: Keychain, forKey key: Key) -> LoginSession? {
        return getSessions(in: keychain).reduce(nil) { (latest: LoginSession?, session: LoginSession) -> LoginSession? in
            if let latest = latest, latest.lastUsedAt > session.lastUsedAt {
                return latest
            }
            return session
        }
    }

    public static func add(_ session: LoginSession, to keychain: Keychain = .app, forKey key: Key = .users) {
        var sessions = getSessions(in: keychain, forKey: key)
        sessions.remove(session)
        sessions.insert(session)
        setSessions(sessions, in: keychain)
    }

    public static func remove(_ session: LoginSession, from keychain: Keychain = .app, forKey key: Key = .users) {
        var sessions = getSessions(in: keychain, forKey: key)
        sessions.remove(session)
        setSessions(sessions, in: keychain)
        ConversationNews.shared.forget(session)
    }

    /// For accounts that do not get a logout of their own. Without this, their offline files would stay on the phone.
    static func removeWithOfflineFiles(where isGone: (LoginSession) -> Bool) {
        let removed = sessions.filter(isGone)
        guard !removed.isEmpty else { return }
        removed.forEach { remove($0) }
        CourseSyncCleanupInteractor.deleteFolders(of: removed)
        removed.forEach { WebStore.remove(of: $0) }
    }

    public static func clearAll(in keychain: Keychain = .app) {
        for key in Key.allCases {
            keychain.removeData(for: key.rawValue)
        }
    }

    /**
     In the past login session were saved in the keychain in a way that they were only accessible when the device was unlocked.
     With the introduction of background sync we need to access sessions while the device is locked. This method deletes the old
     sessions and re-saves them with the proper keychain accessibility value.
     */
    public static func migrateSessionsToBeAccessibleWhenDeviceIsLocked() {
        let sessions = getSessions()
        // Before the first unlock of the phone, nobody can read the logins. They are not gone, so they must not be replaced.
        guard !sessions.isEmpty else { return }
        Keychain.app.removeData(for: Key.users.rawValue)
        setSessions(sessions)
    }

    // MARK: Private Helpers

    private static func getSessions(in keychain: Keychain = .app, forKey key: Key = .users) -> Set<LoginSession> {
        return keychain.getJSON(for: key.rawValue) ?? []
    }

    private static func setSessions(_ sessions: Set<LoginSession>, in keychain: Keychain = .app, forKey key: Key = .users) {
        _ = try? keychain.setJSON(sessions, for: key.rawValue)
    }
}
