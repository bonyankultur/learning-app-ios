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
/// - The text in the editor is compared with the one before the first touch. Canvas gives the editor an old text only after it has opened, so what
///   it was opened with says nothing. The editor's own mark for a change says too little: a tap alone can set it, and a save can take it away.
///   Each writing is heard too, for a text that is typed before the first look.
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
        // For the whole form: after the text was shown as HTML, Canvas can build the editor again.
        let hasTyped = false
        const editors = () => [window.tinymce?.get?.() ?? []].flat().filter(editor => editor.initialized)
        const text = editor => editor.getContent({ format: 'raw' })
        const oldTexts = new Map()
        const changes = new Map()

        const touches = ['pointerdown', 'keydown', 'focusin', 'dragenter', 'beforeinput', 'paste', 'drop']
        const willTouch = () => {
            if (files() !== '0 0') { oldFiles ??= files() }
            editors().forEach(editor => { if (!oldTexts.has(editor.id)) { oldTexts.set(editor.id, text(editor)) } })
        }
        touches.forEach(kind => document.addEventListener(kind, willTouch, true))

        // The editor comes a moment after the page, and its frame tells this page nothing.
        const heard = new WeakSet()
        const watchEditors = () => editors().forEach(editor => {
            const body = editor.getBody()
            if (!heard.has(body)) {
                heard.add(body)
                touches.forEach(kind => body.addEventListener(kind, willTouch, true))
                body.addEventListener('input', () => { hasTyped = true })
                // The person was faster.
                if (!oldTexts.has(editor.id) && editor.isDirty()) { hasTyped = true }
            }
            // Kept for the time in which the editor is away.
            if (oldTexts.has(editor.id)) { changes.set(editor.id, text(editor) !== oldTexts.get(editor.id)) }
        })
        if (isForm()) { setInterval(watchEditors, 300) }

        for (const kind of ['beforeinput', 'input', 'paste', 'cut', 'drop', 'keydown']) {
            document.addEventListener(kind, event => {
                if (kind === 'keydown' && !['Backspace', 'Delete', 'Enter'].includes(event.key)) { return }
                if (event.target.closest?.('.cm-content, textarea')) { hasTyped = true }
            }, true)
        }

        const hasChangedText = () => {
            watchEditors()
            return hasTyped || [...changes.values()].includes(true)
        }

        // Undefined on each other page.
        window.hasChangedForm = () => !isForm() ? undefined : hasChangedText()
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
