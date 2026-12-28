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

import WebKit

/// "Cancel" at the bottom of Canvas's own form for a discussion or an announcement. It leaves the form at once, and the text is gone.
private final class CancelInForm: CoreWebViewFeature {
    private static let messageHandlerName = "cancelInForm"
    /// The mark of Canvas for both kinds of form (FormControlButtons.tsx).
    private static let button = "[data-testid=\"announcement-cancel-button\"]"

    private let isHidden: Bool

    init(isHidden: Bool) {
        self.isHidden = isHidden
    }

    override func apply(on webView: CoreWebView) {
        if isHidden {
            webView.addScript("""
                (() => {
                    const style = document.createElement('style')
                    style.textContent = '\(Self.button) { display: none !important }'
                    document.head.append(style)
                })()
            """)
            return
        }

        webView.addScript("""
            window.addEventListener('click', event => {
                if (!event.target.closest?.('\(Self.button)')) { return }
                if (window.mayLeaveForm) { return }
                event.preventDefault()
                event.stopImmediatePropagation()
                window.webkit.messageHandlers.\(Self.messageHandlerName).postMessage('')
            }, true)
        """)
        webView.handle(Self.messageHandlerName) { [weak webView] _ in
            guard let webView, let page = webView.viewController else { return }
            CloseQuestion.askIfWritten(in: page, router: webView.env.router) { [weak webView] in
                webView?.evaluateJavaScript("""
                    window.mayLeaveForm = true
                    document.querySelector('\(Self.button)')?.click()
                    window.mayLeaveForm = false
                """)
            }
        }
    }
}

extension CoreWebViewFeature {
    /// For a page of the app that has its own "Cancel" at the top.
    static var hideCancelInForm: CoreWebViewFeature { CancelInForm(isHidden: true) }
    /// For a page that was opened for reading. The form stands there after "Edit" in the menu of the page.
    static var askBeforeCancelInForm: CoreWebViewFeature { CancelInForm(isHidden: false) }
}
