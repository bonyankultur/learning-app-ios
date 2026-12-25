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

/// A web view needs its own process, and its start is the longest part of the wait for a saved text. So the page of the course
/// starts it before the person opens the syllabus. The page of the course owns this object while it is on the screen. So there is
/// never more than one web view that nobody uses.
final class PreparedSyllabusWebView {
    private static weak var current: PreparedSyllabusWebView?

    private var webView: CoreWebView?
    private let textSize = UIScreen.main.traitCollection.preferredContentSizeCategory

    init() {
        let webView = CoreWebView(features: [])
        webView.prepareForText()
        self.webView = webView
        Self.current = self
    }

    /// Gives the web view away once. Nil if there is none, or if it was made for another text size.
    static func take() -> CoreWebView? {
        guard let current, current.textSize == UIScreen.main.traitCollection.preferredContentSizeCategory else { return nil }
        defer { current.webView = nil }
        return current.webView
    }
}
