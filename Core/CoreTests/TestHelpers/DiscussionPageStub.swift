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

@testable import Core
import UIKit

/// The page of a discussion with a web page that gives the answer of the test. Put it in a tab that is not chosen: on the screen, the real
/// web page would load too.
enum DiscussionPageStub {

    final class WebView: CoreWebView {
        var answer: Bool? = false

        override func askForUnsentText(timeout: TimeInterval, completion: @escaping (Bool?) -> Void) {
            completion(answer)
        }
    }

    static func make(env: AppEnvironment) -> (page: UIViewController, webView: WebView) {
        let page = DiscussionsAssembly.makeDiscussionEditViewController(
            context: .group("42"),
            topicID: "7",
            isAnnouncement: false,
            environment: env
        )
        let webView = WebView()
        page.view.addSubview(webView)
        return (page, webView)
    }
}
