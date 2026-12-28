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

/// The one question of all pages before something that a person has written goes away. A page with a draft has a question of its own.
enum CloseQuestion {

    /// - parameter message: Only if the person cannot see what the question is about.
    static func ask(on page: UIViewController, router: Router, message: String? = nil, close: @escaping () -> Void) {
        let alert = UIAlertController(title: String(localized: "Close without saving?", bundle: .core), message: message, preferredStyle: .alert)
        alert.addAction(AlertAction(String(localized: "Continue Writing", bundle: .core), style: .cancel))
        alert.addAction(AlertAction(String(localized: "Close Without Saving", bundle: .core), style: .destructive) { _ in close() })
        router.show(alert, from: page, options: .modal())
    }

    /// For a form of Canvas in a web page. If it does not answer in time, it can hold something, and the person must decide.
    static func askIfWritten(in page: UIViewController, router: Router, close: @escaping () -> Void) {
        guard let webView = page.viewIfLoaded?.findAllSubviews(ofType: CoreWebView.self).first else { return close() }
        webView.askForUnsentText(timeout: 2) { [weak page] hasText in
            guard let page else { return }
            // A second tap can come before the answer.
            guard page.presentedViewController == nil else { return }
            if hasText == false { close() } else { ask(on: page, router: router, close: close) }
        }
    }
}
