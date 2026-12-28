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

/// "Edit" in the menu of a discussion. The form opens in the same page, and an answer that the person has begun there goes away with it. Canvas
/// asks nobody.
///
/// Only the way from the page for reading to its form is stopped. "Save" and "Cancel" of the form lead to other addresses.
final class AskBeforeForm: CoreWebViewFeature {
    /// The person has said yes, or nothing was written. It counts for one load only.
    private var mayPass = false

    /// - returns: True if the web view must not go there now. It goes by itself as soon as it may.
    func stops(_ request: URLRequest, isMainFrame: Bool, in webView: CoreWebView) -> Bool {
        guard isMainFrame, request.url?.isDiscussionForm == true else { return false }
        // First of all, so that it is used up: while the load begins, the web view can have the address of the form already.
        if mayPass {
            mayPass = false
            return false
        }
        guard webView.url?.isDiscussionForm == false, let page = webView.viewController else { return false }

        CloseQuestion.askIfWritten(in: page, router: webView.env.router) { [weak self, weak webView] in
            self?.mayPass = true
            webView?.load(request)
        }
        return true
    }

    // After two quick taps, one of the two loads never comes to the question above.
    override func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { mayPass = false }
    override func webView(_ webView: WKWebView, didFail navigation: WKNavigation!) { mayPass = false }
}

extension CoreWebViewFeature {
    /// For a page in which a person reads a discussion and can answer.
    static var askBeforeForm: CoreWebViewFeature { AskBeforeForm() }
}
