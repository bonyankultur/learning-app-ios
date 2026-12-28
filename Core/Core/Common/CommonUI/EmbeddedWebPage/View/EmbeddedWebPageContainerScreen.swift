//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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

import SwiftUI

public struct EmbeddedWebPageContainerScreen: View {
    @ObservedObject private var viewModel: EmbeddedWebPageContainerViewModel
    @Environment(\.viewController) private var viewController
    @Environment(\.appEnvironment) private var env
    private var features: [CoreWebViewFeature] = [
        .disableZoom,
        .darkModeForWebDiscussions,
        .forceDisableHorizontalScroll,
        .hidePeerReviewLinkInWebDiscussions,
        .rememberFields
    ]

    var isForReading: Bool { viewModel.isForReading }

    public init(
        viewModel: EmbeddedWebPageContainerViewModel,
        isPullToRefreshEnabled: Bool
    ) {
        self.viewModel = viewModel

        if !viewModel.isForReading {
            // No pull to refresh: a new load would empty the form.
            features.append(.hideCancelInForm)
        } else {
            features += [.askBeforeForm, .askBeforeCancelInForm]
            if isPullToRefreshEnabled { features.append(.pullToRefresh) }
        }
    }

    public var body: some View {
        WebSession(url: viewModel.url) { sessionURL in
            WebView(
                url: sessionURL,
                // The pictures there are of students too.
                features: env.app == .teacher && isForReading ? features + [.disableShareMenu] : features,
                canToggleTheme: true,
                configuration: viewModel.webViewConfig
            )
            .featuresContext(viewModel.context)
            // A teacher reads here what the students have written, with their files.
            .userInfoOfLinks(env.app == .teacher ? StudentFile.userInfoOfLinks : nil)
            .onProvisionalNavigationStarted { webView, navigation in
                viewModel.webView(webView, didStartProvisionalNavigation: navigation)
            }
            .onAppear {
                viewModel.viewController = viewController.value
                UnsentPages.watchTheWayBack(of: viewController.value, env: env)
            }
        }
        .navBarItems(leading: viewModel.leadingNavigationButton)
        .navigationTitles(title: viewModel.navTitle, subtitle: viewModel.subTitle, style: .color(viewModel.contextColor))
    }
}
