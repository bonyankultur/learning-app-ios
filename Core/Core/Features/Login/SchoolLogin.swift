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

import UIKit

/// The one school that this app belongs to: its server, the app's key there, and its colour.
///
/// The values are in Info.plist, and they are written when the app is signed. So the public code holds no address
/// and no key. This is the only place that decides which server the app can log in to.
public struct SchoolLogin {

    static let key = "SchoolLogin"

    let host: String
    let client: APIVerifyClient
    let color: UIColor
    let name: String
    /// Only a build that is signed for push can register for it. Without this, iOS shows an error to the person.
    public let hasPush: Bool
    /// While the school tests push, everybody is asked for permission at the first start after the login.
    let isPushTest: Bool

    /// A page of the school. Without an address, the app shows no button for it.
    public let privacyURL: URL?
    /// "source": where everybody can get the source code of this app. "{version}" in it stands for the version, because the address must lead to
    /// the code of exactly this one. Without an address, the page with the licences says nothing about it.
    let sourceURL: URL?

    /// "pupils": false is for a school where only the teachers have a login. The app then leaves out what only a pupil or a parent would
    /// read or do, because it would lead nowhere or say something untrue. Without the word, the app is for all.
    let hasPupils: Bool
    /// "callHome": the way to the phone numbers of a family. Without pupils it is off, until the school switches it on.
    let hasCallHome: Bool
    /// "support": who gets a mail about a fault in the app. Without an address, the app shows no row for it.
    let supportAddress: String?

    var baseURL: URL? { URL(string: "https://\(host)") }

    public static var current: SchoolLogin? {
        SchoolLogin(values: testValues ?? Bundle.main.object(forInfoDictionaryKey: key) as? [String: Any])
    }

    /// Only a debug build takes other values, so that a UI test can point it to a temporary server.
    private static var testValues: [String: Any]? {
        #if DEBUG
        UserDefaults.standard.dictionary(forKey: key)
        #else
        nil
        #endif
    }

    init?(values: [String: Any]?) {
        guard let host = values?["host"] as? String, !host.isEmpty,
              let id = values?["clientID"] as? String,
              let secret = values?["clientSecret"] as? String
        else { return nil }
        self.host = host
        self.color = UIColor(hexString: values?["color"] as? String) ?? .textDarkest
        self.privacyURL = (values?["privacy"] as? String).flatMap { URL(string: $0) }
        self.sourceURL = (values?["source"] as? String).flatMap { Self.sourceURL($0, version: Self.appVersion) }
        self.hasPush = values?["push"] as? Bool ?? false
        self.isPushTest = values?["pushTest"] as? Bool ?? false
        self.hasPupils = values?["pupils"] as? Bool ?? true
        self.hasCallHome = values?["callHome"] as? Bool ?? hasPupils
        self.supportAddress = (values?["support"] as? String).flatMap { $0.contains("@") ? $0 : nil }
        self.name = Bundle.main.displayName
        self.client = APIVerifyClient(authorized: true, base_url: URL(string: "https://\(host)"), client_id: id, client_secret: secret)
    }

    static var appVersion: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String }

    /// - returns: Nil if the address needs a version and there is none. A wrong address is worse than none.
    static func sourceURL(_ address: String, version: String?) -> URL? {
        let place = "{version}"
        guard address.contains(place) else { return URL(string: address) }
        guard let version, !version.isEmpty else { return nil }
        return URL(string: address.replacingOccurrences(of: place, with: version))
    }

    /// Also true in a build without a school.
    public static var servesPupils: Bool { current?.hasPupils ?? true }
    public static var offersCallHome: Bool { current?.hasCallHome ?? true }

    enum Picture: String {
        case logo = "SchoolLogo"
        case symbol = "SchoolSymbol"
    }

    /// The school's own pictures. They are put into the app before it is signed, see scripts/dress-app.py.
    static func picture(_ picture: Picture, isDark: Bool) -> UIImage? {
        (isDark ? UIImage(named: picture.rawValue + "Dark") : nil) ?? UIImage(named: picture.rawValue)
    }

    /// An account from another server, for example from an earlier version of the app, must not open again.
    public func forgetOtherServers() {
        // Without the address of the school, each account would look like one of another server.
        guard let baseURL else { return }
        LoginSession.removeWithOfflineFiles { $0.baseURL.host() != baseURL.host() || $0.baseURL.port != baseURL.port }
    }
}
