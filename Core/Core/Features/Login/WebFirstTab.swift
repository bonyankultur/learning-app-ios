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
import WebKit

/// The first Tab on a web page with a form. As long as nobody has chosen a field, iPadOS gives the key to nobody, and the page never hears of it.
/// From then on the system goes through the fields by itself, forward and back, and a command of ours would only disturb it.
///
/// The script only chooses the first field. It reads no value and no key, and nothing of it leaves the page.
enum WebFirstTab {

    /// The page cannot see or change what stands here.
    private static let world = WKContentWorld.world(name: "WebFirstTab")

    /// - parameter action: A method of the page that shows the web view. That page must have the keyboard until then.
    /// - returns: Nothing once the web view has the keyboard.
    static func keyCommands(for webView: WKWebView, action: Selector) -> [UIKeyCommand] {
        guard !hasKeyboard(webView) else { return [] }
        let command = UIKeyCommand(input: "\t", modifierFlags: [], action: action)
        // Else the system takes the key first.
        command.wantsPriorityOverSystemBehavior = true
        return [command]
    }

    static func chooseFirstField(in webView: WKWebView) {
        // Without the keyboard in the web view, the field would be chosen and get no letters.
        webView.becomeFirstResponder()
        webView.evaluateJavaScript(script, in: nil, in: world)
    }

    static func hasKeyboard(_ view: UIView) -> Bool {
        view.isFirstResponder || view.subviews.contains(where: hasKeyboard)
    }

    static let script = """
    (() => {
        const canBeChosen = element => element.tabIndex >= 0
            && element.matches('select, textarea, input:not([type=submit], [type=button], [type=reset], [type=image], [type=checkbox], [type=radio])')
            && !element.matches(':disabled')
            && !element.closest('[inert]')
            && element.checkVisibility({ visibilityProperty: true, checkVisibilityCSS: true })
        const current = document.activeElement
        // The person is in a page inside this page.
        if (current?.matches('iframe, frame, object, embed')) { return }
        const field = current && canBeChosen(current) ? current : [...document.querySelectorAll('input, select, textarea')].find(canBeChosen)
        // A field that the page has chosen itself has no caret yet. Only a new choice brings one.
        if (field === current) { current.blur() }
        field?.focus({ focusVisible: true })
    })()
    """
}
