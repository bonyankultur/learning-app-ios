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

/// Tab and Shift-Tab on a keyboard, for the form of a web page. In a web view iPadOS keeps the key for itself in a field with one line, and the
/// page never hears of it.
///
/// The script only moves the focus. It reads no value and no key, and nothing of it leaves the page.
enum WebFormFocus {

    /// The page cannot see or change what stands here.
    static let world = WKContentWorld.world(name: "WebFormFocus")

    /// - parameters: Methods of the page that shows the web view.
    static func keyCommands(next: Selector, previous: Selector) -> [UIKeyCommand] {
        [
            UIKeyCommand(input: "\t", modifierFlags: [], action: next),
            UIKeyCommand(input: "\t", modifierFlags: .shift, action: previous)
        ].map {
            // Else the system or the field takes the key first.
            $0.wantsPriorityOverSystemBehavior = true
            return $0
        }
    }

    /// Call it before the first page loads.
    static func install(in webView: WKWebView) {
        webView.configuration.userContentController.addUserScript(
            WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world)
        )
    }

    static func move(isForward: Bool, in webView: WKWebView) {
        // Without the keyboard in the web view, the field would have the focus and get no letters.
        let hadKeyboard = hasKeyboard(webView)
        if !hadKeyboard { webView.becomeFirstResponder() }
        webView.evaluateJavaScript(moveScript(isForward: isForward, hadKeyboard: hadKeyboard), in: nil, in: world)
    }

    static func hasKeyboard(_ view: UIView) -> Bool {
        view.isFirstResponder || view.subviews.contains(where: hasKeyboard)
    }

    /// - parameter hadKeyboard: False if the web view gets the keyboard only now. Then the page cannot have heard of the key.
    static func moveScript(isForward: Bool, hadKeyboard: Bool = true) -> String {
        "globalThis.moveFocus?.(\(isForward), \(hadKeyboard))"
    }

    /// If the page moves the focus itself for the same key, before or after the app, only one of the two may count.
    private static let script = """
    (() => {
        const samePress = 100
        let isMoving = false
        let pageMovedAt = -Infinity
        let appMovedAt = -Infinity
        let appTarget = null

        const focus = element => {
            isMoving = true
            element.focus({ focusVisible: true })
            isMoving = false
        }

        document.addEventListener('focusin', event => {
            if (isMoving) { return }
            const now = performance.now()
            if (now - appMovedAt < samePress && appTarget?.isConnected) {
                if (event.target !== appTarget) { focus(appTarget) }
            } else {
                pageMovedAt = now
            }
        }, true)

        const isField = element => element.matches(
            'select, textarea, input:not([type=submit], [type=button], [type=reset], [type=image], [type=checkbox], [type=radio])'
        )
        const canHaveFocus = element => element.tabIndex >= 0
            && !element.matches(':disabled')
            && !element.closest('[inert]')
            && element.checkVisibility({ visibilityProperty: true, checkVisibilityCSS: true })
        const order = element => element.tabIndex || Infinity
        // A field can stand outside its form and name it.
        const formOf = element => element?.form ?? element?.closest('form')
        const elements = form => [...document.querySelectorAll('input, select, textarea, button, a[href]')]
            .filter(element => formOf(element) === form && canHaveFocus(element))
            .sort((one, other) => order(one) === order(other) ? 0 : order(one) - order(other))

        globalThis.moveFocus = (isForward, hadKeyboard) => {
            if (hadKeyboard && performance.now() - pageMovedAt < samePress) { return }
            const current = document.activeElement
            // The person is in a page inside this page. The next letters would go into the wrong form.
            if (current?.matches('iframe, frame, object, embed')) { return }
            if (!hadKeyboard && current && isField(current)) {
                // The page has chosen the field, but it has no caret yet, and only a new focus brings one.
                isMoving = true
                current.blur()
                appTarget = current
                appMovedAt = performance.now()
                focus(current)
                return
            }
            const form = formOf(current) ?? [...document.forms].find(form => elements(form).some(isField))
            const all = form ? elements(form) : []
            if (all.length === 0) { return }
            const index = all.indexOf(current)
            const start = isForward ? all.find(isField) ?? all[0] : all.at(-1)
            appTarget = index < 0 ? start : all.at((index + (isForward ? 1 : -1)) % all.length)
            appMovedAt = performance.now()
            focus(appTarget)
        }
    })()
    """
}
