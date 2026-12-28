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

/// Lets `CoreWebView.askForUnsentText` know what the person has changed in Canvas's form for a discussion or an announcement. An old text that
/// nobody has touched does not count. The form can also stand in a page that was opened for reading, after "Edit" in the menu of that page.
///
/// - A field with one line, such as the title, remembers what stood in it when the person first came to it.
/// - The editor knows itself if it was changed. Canvas gives it the old text only after it has opened, so what it was opened with says nothing,
///   and after only a tap it can call that old text a change. So its text is compared with the last one before the change. It does not see each
///   kind of writing, for example a text that is spoken, so its page is heard too.
/// - Canvas can also show the text as HTML. The editor hears nothing of a change there.
/// - A file is there, or gone, if the marks beside the text are others than before the first touch.
///
/// A text that is taken away again still counts. Nothing of all that leaves the page.
private final class RememberFields: CoreWebViewFeature {
    private let script = """
    (() => {
        const isForm = () => /\\/(new|edit)\\/?$/.test(location.pathname)

        const opened = new WeakMap()
        const isText = element => element?.matches?.('input:not([type]), input[type="text"], input[type="number"]')
        document.addEventListener('focusin', event => {
            const field = event.target
            if (isText(field) && !opened.has(field)) { opened.set(field, field.value) }
        }, true)

        // The marks that Canvas gives a file beside the text, and the button to attach one (RemovableItem.tsx, AttachmentDisplay.tsx). While a
        // file is on its way, both are away.
        const count = mark => document.querySelectorAll(`[data-testid="${mark}"]`).length
        const files = () => `${count('removable-item')} ${count('attach-btn')}`
        let oldFiles
        for (const kind of ['pointerdown', 'keydown', 'dragenter']) {
            document.addEventListener(kind, () => { if (files() !== '0 0') { oldFiles ??= files() } }, true)
        }

        let hasTypedHTML = false
        for (const kind of ['beforeinput', 'input', 'paste', 'cut', 'drop', 'keydown']) {
            document.addEventListener(kind, event => {
                if (kind === 'keydown' && !['Backspace', 'Delete', 'Enter'].includes(event.key)) { return }
                if (event.target.closest?.('.cm-content, textarea')) { hasTypedHTML = true }
            }, true)
        }

        const editors = () => [window.tinymce?.get?.() ?? []].flat()
        const oldTexts = new WeakMap()
        const typed = new WeakSet()
        const text = editor => editor.getContent({ format: 'raw' })
        const watchEditors = () => editors().filter(editor => editor.initialized && !editor.isDirty()).forEach(editor => {
            const body = editor.getBody()
            if (!oldTexts.has(body)) { body.addEventListener('input', () => typed.add(body)) }
            if (!typed.has(body)) { oldTexts.set(body, text(editor)) }
        })
        // The editor comes a moment after the page, and its frame tells this page nothing.
        if (isForm()) { setInterval(watchEditors, 300) }
        const isChanged = editor => typed.has(editor.getBody?.())
            || (editor.isDirty?.() !== false && text(editor) !== oldTexts.get(editor.getBody()))

        // Undefined on each other page.
        window.hasChangedForm = () => !isForm() ? undefined : hasTypedHTML
            || editors().some(isChanged)
            || (oldFiles !== undefined && files() !== oldFiles)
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
