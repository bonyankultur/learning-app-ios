//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

public enum MessageDetailsAssembly {

    private enum Page {
        /// Each message for itself, the newest one at the top.
        case letters
        /// One talk, with the field for the answer at the bottom.
        case talk
    }

    /// The only place that chooses between them.
    private static let page = Page.talk
    /// The page has a field, and the last draft of the conversation stands in it.
    static var opensDraft: Bool { page == .talk }

    public static func makeViewController(
        conversationID: String,
        allowArchive: Bool,
        env: AppEnvironment
    ) -> UIViewController {
        makeViewController(conversationID: conversationID, allowArchive: allowArchive, openedFrom: nil, env: env)
    }

    /// - parameters:
    ///   - openedFrom: See `TalkViewModel`.
    ///   - earlierText: See `TalkFieldViewModel`.
    static func makeViewController(
        conversationID: String,
        allowArchive: Bool,
        openedFrom: GuardianTalk?,
        earlierText: TalkFieldViewModel.EarlierText? = nil,
        env: AppEnvironment
    ) -> UIViewController {
        let interactor = MessageDetailsInteractorLive(env: env, conversationID: conversationID)
        let studentAccessInteractor = StudentAccessInteractorLive(env: env)
        let viewModel = MessageDetailsViewModel(
            interactor: interactor,
            studentAccessInteractor: studentAccessInteractor,
            myID: env.currentSession?.userID ?? "",
            allowArchive: allowArchive,
            env: env
        )
        let controller: UIViewController
        switch page {
        case .letters:
            controller = CoreHostingController(MessageDetailsView(model: viewModel), env: env)
        case .talk:
            let model = makeTalk(details: viewModel, env: env)
            model.openedFrom = openedFrom
            model.field.earlierText = earlierText
            let talk = CoreHostingController(TalkView(model: model), env: env)
            talk.startWithoutRoomForKeyboard()
            controller = talk
            model.didArriveAtNewest = { [weak talk] in talk?.noticeRefresh?.personDidArrive() }
            model.didAppear = { [weak talk] in talk?.noticeRefresh?.personIsPerhapsBack() }
        }
        controller.noticeRefresh = NoticeRefresh(
            newsPlace: page == .talk ? .end : .beginning,
            scrollView: { [weak controller] in controller?.viewIfLoaded?.outermostScrollView },
            // An own answer from another device is no reason to keep the notice of somebody else silent.
            news: { [weak viewModel] in viewModel?.idsOfOthersMessages ?? [] },
            hasOneNoticeForEach: true,
            refresh: { [weak viewModel] completion in viewModel?.newsDidCome.send(completion) },
            hasFailed: { [weak viewModel] in viewModel?.isNotUpdated == true }
        )
        controller.noticeRefresh?.showNewsWhenTheAppComesBack()
        controller.noticeRefresh?.follow(Liveline.shared.news(of: conversationID), isLineReady: { Liveline.shared.isReady })
        return controller
    }

    static func makeTalk(details: MessageDetailsViewModel, env: AppEnvironment) -> TalkViewModel {
        let myID = env.currentSession?.userID ?? ""
        let receivers = TalkReceivers(myID: myID, reader: env.app, interactor: FamilyInteractorLive(env: env))
        let store = MessageDraftStore()
        let session = env.sessionOfNewPage
        let field = TalkFieldViewModel(
            receivers: receivers,
            lastDraft: { id in session.flatMap { store.lastDraft(inConversation: id, of: $0) } },
            makeCompose: { ComposeMessageAssembly.makeViewModel(options: $0, draftStore: store, env: env) },
            didSend: { [weak details] in details?.refreshDidTrigger.send {} }
        )
        return TalkViewModel(
            details: details,
            receivers: receivers,
            field: field,
            myID: myID,
            reader: env.app
        )
    }

#if DEBUG

    public static func makePreview(env: AppEnvironment,
                                   subject: String,
                                   messages: [ConversationMessage])
    -> MessageDetailsView {
        let interactor = MessageDetailsInteractorPreview(env: env, subject: subject, messages: messages)
        let studentAccessInteractor = StudentAccessInteractorPreview(env: env)

        let viewModel = MessageDetailsViewModel(
            interactor: interactor,
            studentAccessInteractor: studentAccessInteractor,
            myID: env.currentSession?.userID ?? "",
            allowArchive: true,
            env: env
        )
        return MessageDetailsView(model: viewModel)
    }

#endif
}
