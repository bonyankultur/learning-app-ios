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

/// A long press on a picture or a link in a web page offers to share, save or copy it, and on an iPad it can be dragged to another app.
private class DisableShareMenu: CoreWebViewFeature {
    private let script = """
        (() => {
            const style = document.createElement('style')
            const place = document.head ?? document.documentElement
            style.textContent = '* { -webkit-touch-callout: none !important; -webkit-user-drag: none !important; }'
            place.appendChild(style)
        })()
        """

    override func apply(on webView: CoreWebView) {
        webView.allowsLinkPreview = false
        // An external tool or a quiz can stand in a frame.
        webView.addScript(script, forMainFrameOnly: false)
    }
}

public extension CoreWebViewFeature {

    static var disableShareMenu: CoreWebViewFeature {
        DisableShareMenu()
    }
}
