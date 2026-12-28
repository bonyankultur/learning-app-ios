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

/// Lets `CoreWebView.askForUnsentText` count a field with one line, such as the title of a discussion, but only if the person has changed it. A
/// field remembers what stood in it when the person first came to it. A file counts too, if there are more or fewer of them than before the first
/// touch. Nothing of that leaves the page.
private final class RememberFields: CoreWebViewFeature {
    private let script = """
    (() => {
        const opened = new WeakMap()
        const isText = element => element?.matches?.('input:not([type]), input[type="text"], input[type="number"]')
        document.addEventListener('focusin', event => {
            const field = event.target
            if (isText(field) && !opened.has(field)) { opened.set(field, field.value) }
        }, true)
        // The mark that Canvas gives a file beside the text (RemovableItem.tsx).
        const countFiles = () => document.querySelectorAll('[data-testid="removable-item"]').length
        let oldFiles
        for (const kind of ['pointerdown', 'keydown']) {
            document.addEventListener(kind, () => { oldFiles ??= countFiles() }, true)
        }
        window.hasChangedForm = () => (oldFiles !== undefined && countFiles() !== oldFiles)
            || [...document.querySelectorAll('input')].some(field => opened.has(field) && field.value !== opened.get(field))
    })()
    """

    override func apply(on configuration: WKWebViewConfiguration) {
        // Before the page can put the person into the first field.
        configuration.userContentController.addUserScript(
            WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
    }
}

extension CoreWebViewFeature {
    static var rememberFields: CoreWebViewFeature { RememberFields() }
}
