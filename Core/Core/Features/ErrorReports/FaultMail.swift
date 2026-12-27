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

/// A person tells the school about a fault in the app with a mail that is begun for them. It says which app and which phone, and nothing about
/// the person. Canvas has a form for this too, but nobody hears of what is written there.
struct FaultMail {
    let address: String

    /// Nil if the school has given no address.
    init?(school: SchoolLogin? = SchoolLogin.current) {
        guard let address = school?.supportAddress else { return nil }
        self.address = address
    }

    /// - parameters:
    ///   - open: Opens an address outside the app, and says if the phone could do it.
    func write(from page: UIViewController, env: AppEnvironment, open: (URL, @escaping (Bool) -> Void) -> Void) {
        guard let url = url() else { return }
        open(url) { isOpen in
            if !isOpen { showAddress(on: page, env: env) }
        }
    }

    /// The phone has no app for mails, so the person can write from another place.
    private func showAddress(on page: UIViewController, env: AppEnvironment) {
        let alert = UIAlertController(title: String(localized: "Report a Fault", bundle: .core), message: address, preferredStyle: .alert)
        alert.addAction(AlertAction(String(localized: "Copy the Address", bundle: .core), style: .default) { _ in
            UIPasteboard.general.string = address
        })
        alert.addAction(AlertAction(String(localized: "Close", bundle: .core), style: .cancel))
        env.router.show(alert, from: page, options: .modal())
    }

    func url(
        appName: String = Bundle.main.displayName,
        version: String = Self.version,
        system: String = UIDevice.current.systemVersion,
        model: String = Self.model
    ) -> URL? {
        let body = [
            String(localized: "What did you do?", bundle: .core),
            String(localized: "What happened?", bundle: .core),
            String(localized: "Write no names of pupils. Send no pictures that show names.", bundle: .core),
            "App: \(version) · iOS: \(system) · \(model)"
        ]
        var mail = URLComponents()
        mail.scheme = "mailto"
        mail.path = address
        mail.queryItems = [
            URLQueryItem(name: "subject", value: String(localized: "Fault in the \(appName) app", bundle: .core)),
            URLQueryItem(name: "body", value: body.joined(separator: "\n\n"))
        ]
        return mail.url
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "-") (\(info?["CFBundleVersion"] as? String ?? "-"))"
    }

    /// For example "iPhone17,1". UIDevice only says "iPhone".
    static var model: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: info.machine) { bytes in
            String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8) ?? "-"
        }
    }
}
