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

import UIKit

public enum InboxAssembly {

    public static func makeInboxViewController() -> UIViewController {
        let env = AppEnvironment.shared
        let messageInteractor = InboxMessageInteractorLive(env: env,
                                                    tabBarCountUpdater: .init(),
                                                    messageListStateUpdater: .init())
        let favouriteInteractor = InboxMessageFavouriteInteractorLive(env: env)
        let inboxSettingsInteractor = InboxSettingsInteractorLive(environment: env)
        let viewModel = InboxViewModel(
            messageInteractor: messageInteractor,
            favouriteInteractor: favouriteInteractor,
            inboxSettingsInteractor: inboxSettingsInteractor,
            env: env
        )

        let inboxVC = InboxViewController(model: viewModel)
        loadAtNews(inboxVC, viewModel)
        // TODO: Remove the condition once horizon-specific logic is no longer needed.
        if AppEnvironment.shared.app != .horizon {
            inboxVC.navigationItem.titleView = Core.Brand.shared.headerImageView()
        }

        let nav = CoreNavigationController(rootViewController: inboxVC)
        nav.navigationBar.useGlobalNavStyle()
        return nav
    }

    public static func makeInboxViewControllerForParent() -> UIViewController {
        let env = AppEnvironment.shared
        let messageInteractor = InboxMessageInteractorLive(env: env, tabBarCountUpdater: .init(), messageListStateUpdater: .init())
        let favouriteInteractor = InboxMessageFavouriteInteractorLive(env: env)
        let inboxSettingsInteractor = InboxSettingsInteractorLive(environment: env)
        let viewModel = InboxViewModel(
            messageInteractor: messageInteractor,
            favouriteInteractor: favouriteInteractor,
            inboxSettingsInteractor: inboxSettingsInteractor,
            env: env
        )

        let controller = CoreHostingController(InboxView(model: viewModel))
        loadAtNews(controller, viewModel)

        let titleView = TitleSubtitleView.create()
        titleView.title = String(localized: "Inbox", bundle: .core)
        controller.navigationItem.titleView = titleView
        return controller
    }

    private static func loadAtNews(_ page: UIViewController, _ model: InboxViewModel) {
        let refresh = NoticeRefresh(
            // In a list of SwiftUI, only this one scrolls.
            scrollView: { [weak page] in page?.viewIfLoaded?.findAllSubviews(ofType: UICollectionView.self).first },
            // No notice stays silent because of the list.
            news: { [] },
            refresh: { [weak page, weak model] completion in
                guard let model else { return completion() }
                model.loadNewest(
                    mayWrite: { [weak page] in page?.noticeRefresh?.waitForTheFinger($0) ?? $0(false) },
                    completion: completion
                )
            },
            hasFailed: { [weak model] in model?.hasMissedNewest == true }
        )
        page.noticeRefresh = refresh
        refresh.follow(MessageNews.shared.didGetNotice.eraseToAnyPublisher())
        refresh.showNewsWhenTheAppComesBack()
        model.didArriveAtNewest = { [weak page] in page?.noticeRefresh?.personIsPerhapsBack() }
    }

#if DEBUG

    public static func makePreview(environment: AppEnvironment,
                                   messages: [InboxMessageListItem])
    -> InboxView {
        let messageInteractor = InboxMessageInteractorPreview(environment: environment, messages: messages)
        let favouriteInteractor = InboxMessageFavouriteInteractorLive(env: environment)
        let inboxSettingsInteractor = InboxSettingsInteractorPreview()
        let viewModel = InboxViewModel(
            messageInteractor: messageInteractor,
            favouriteInteractor: favouriteInteractor,
            inboxSettingsInteractor: inboxSettingsInteractor,
            env: environment
        )
        return InboxView(model: viewModel)
    }

#endif
}
